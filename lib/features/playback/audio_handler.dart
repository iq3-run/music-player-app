import 'dart:async';

import 'package:audio_service/audio_service.dart' hide PlaybackState;
import 'package:audio_service/audio_service.dart' as service;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:music_player/features/car/car_browser.dart';
import 'package:music_player/features/library/library_controller.dart';
import 'package:music_player/features/playback/playback_controller.dart';
import 'package:rxdart/rxdart.dart';
import 'package:song_audio/song_audio.dart';

/// Connects playback to the notification, the lock screen, Bluetooth and the
/// car.
class MusicAudioHandler extends BaseAudioHandler {
  new(this._container) {
    _car.start();
    _container.listen(playbackProvider, (before, now) {
      if (before?.song != now.song) unawaited(_publishSong(now.song));
      _publishState(now);
    }, fireImmediately: true);
    // Jumps within a song; steady progress needs no reports.
    _container.listen(positionProvider, (before, now) {
      final expected = playbackState.value.position;
      final actual = now.value;
      if (actual != null &&
          (actual - expected).abs() > const Duration(seconds: 1)) {
        _publishState(_container.read(playbackProvider));
      }
    });
  }

  final ProviderContainer _container;
  late final _car = CarBrowser(_container);

  PlaybackController get _playback =>
      _container.read(playbackProvider.notifier);

  Future<void> _publishSong(Song? song) async {
    if (song == null) return mediaItem.add(null);
    final item = MediaItem(
      id: song.path,
      title: song.title,
      artist: song.artist,
      album: song.album,
      genre: song.genre,
      duration: song.duration,
    );
    mediaItem.add(item);
    final cover = await _container.read(
      artworkProvider(song.artworkKey).future,
    );
    if (cover != null && mediaItem.value == item) {
      mediaItem.add(item.copyWith(artUri: cover));
    }
  }

  void _publishState(PlaybackState state) => playbackState.add(
    service.PlaybackState(
      controls: [
        MediaControl.skipToPrevious,
        if (state.playing) MediaControl.pause else MediaControl.play,
        MediaControl.skipToNext,
      ],
      androidCompactActionIndices: const [0, 1, 2],
      systemActions: const {MediaAction.seek},
      processingState: state.song == null
          ? AudioProcessingState.idle
          : AudioProcessingState.ready,
      playing: state.playing,
      updatePosition: _container.read(songPlayerProvider).position,
      speed: state.sound.speed,
      queueIndex: state.queue.index,
    ),
  );

  @override
  Future<void> play() => _playback.play();

  @override
  Future<void> pause() => _playback.pause();

  @override
  Future<void> stop() async {
    await _playback.pause();
    await super.stop();
  }

  @override
  Future<void> seek(Duration position) => _playback.seek(position);

  @override
  Future<void> skipToNext() => _playback.next();

  @override
  Future<void> skipToPrevious() => _playback.previous();

  @override
  Future<void> fastForward() => _playback.seekBy(const Duration(seconds: 10));

  @override
  Future<void> rewind() => _playback.seekBy(const Duration(seconds: -10));

  @override
  Future<List<MediaItem>> getChildren(
    String parentMediaId, [
    Map<String, dynamic>? options,
  ]) => _car.children(parentMediaId, options);

  @override
  ValueStream<Map<String, dynamic>> subscribeToChildren(String parentMediaId) =>
      _car.changes(parentMediaId);

  @override
  Future<List<MediaItem>> search(
    String query, [
    Map<String, dynamic>? extras,
  ]) => _car.search(query);

  @override
  Future<void> playFromMediaId(
    String mediaId, [
    Map<String, dynamic>? extras,
  ]) => _car.play(mediaId);

  @override
  Future<void> playFromSearch(
    String query, [
    Map<String, dynamic>? extras,
  ]) async {
    if (await _car.playSpoken(query, extras)) return;
    // Shown by the car until the next report. What is playing goes on.
    playbackState.add(
      playbackState.value.copyWith(
        errorCode: 1,
        errorMessage: query.trim().isEmpty ? '曲がありません' : '「$query」は見つかりませんでした',
      ),
    );
  }
}
