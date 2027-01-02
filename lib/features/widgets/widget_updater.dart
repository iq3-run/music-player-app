import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:music_player/features/library/library_controller.dart';
import 'package:music_player/features/playback/playback_controller.dart';
import 'package:music_player/features/playlists/playlist.dart';
import 'package:music_player/features/playlists/playlists_controller.dart';
import 'package:music_widgets/music_widgets.dart';
import 'package:song_audio/song_audio.dart';

final musicWidgetsProvider = Provider<MusicWidgets>(
  (ref) => const AndroidMusicWidgets(),
);

/// Not a playlist of its own, but shown like one.
const _favoritesId = 'favorites';

/// Each update wakes the home screen, so a moving bar has to do with this.
const _progressInterval = Duration(seconds: 5);

/// Keeps the home screen widgets up to date, and does what they ask for.
class WidgetUpdater implements WidgetCommands {
  new(this._container);

  final ProviderContainer _container;
  Duration _shownPosition = Duration.zero;

  MusicWidgets get _widgets => _container.read(musicWidgetsProvider);
  PlaybackController get _playback =>
      _container.read(playbackProvider.notifier);

  void start() {
    unawaited(_start().catchError(_report));
  }

  Future<void> _start() async {
    _container
      ..listen(_playlistsProvider, (_, playlists) {
        if (playlists.value case final p?) {
          unawaited(_widgets.showPlaylists(p).catchError(_report));
        }
      }, fireImmediately: true)
      // Listened to from the start, so that pressing a button works at once.
      ..listen(playbackProvider, (_, _) {});
    await _widgets.listen(this);
    // Until then, the widgets rightly show the song from last time.
    await _playback.restored;
    _container
      ..listen(_playbackProvider, (_, _) => _showPlayback())
      ..listen(positionProvider, (_, position) {
        final now = position.value;
        if (now != null && (now - _shownPosition).abs() >= _progressInterval) {
          _showPlayback();
        }
      });
    _showPlayback();
  }

  void _showPlayback() {
    final (:song, :playing, :cover) = _container.read(_playbackProvider);
    _shownPosition = _container.read(songPlayerProvider).position;
    unawaited(
      _widgets
          .showPlayback(
            song == null
                ? null
                : WidgetPlayback(
                    title: song.title,
                    artist: song.artist,
                    cover: cover,
                    playing: playing,
                    progress: song.duration == Duration.zero
                        ? 0
                        : _shownPosition.inMilliseconds /
                              song.duration.inMilliseconds,
                  ),
          )
          .catchError(_report),
    );
  }

  /// The widgets are an extra: the app works without them.
  static void _report(Object error) => debugPrint('Widgets failed: $error');

  @override
  Future<void> toggle() async {
    await _playback.restored;
    await _playback.toggle();
  }

  @override
  Future<void> next() => _playback.next();

  @override
  Future<void> previous() => _playback.previous();

  @override
  Future<void> playPlaylist(String id) async {
    final playlists = await _container.read(playlistsProvider.future);
    final library = await _container.read(libraryProvider.future);
    final paths = id == _favoritesId
        ? playlists.favorites
        : playlists.find(id)?.paths ?? const [];
    final songs = library.at(paths);
    await (id == _favoritesId
        ? _playback.playSongs(songs)
        : _playback.resumePlaylist(songs, id));
  }
}

typedef _Playback = ({Song? song, bool playing, Uri? cover});

final _playbackProvider = Provider<_Playback>((ref) {
  final song = ref.watch(playbackProvider.select((s) => s.song));
  return (
    song: song,
    playing: ref.watch(playbackProvider.select((s) => s.playing)),
    cover: song == null
        ? null
        : ref.watch(artworkProvider(song.artworkKey)).value,
  );
});

/// Those with something to play, the favorites first.
final _playlistsProvider = FutureProvider<List<WidgetPlaylist>>((ref) async {
  final playlists = await ref.watch(playlistsProvider.future);
  final library = await ref.watch(libraryProvider.future);
  final shown = <WidgetPlaylist>[];
  for (final p in [
    Playlist(id: _favoritesId, name: 'お気に入り', paths: playlists.favorites),
    ...playlists.all,
  ]) {
    final songs = [for (final path in p.paths) ?library.byPath[path]];
    if (songs.isEmpty) continue;
    shown.add(
      WidgetPlaylist(
        id: p.id,
        name: p.name,
        songCount: songs.length,
        cover: await ref.watch(artworkProvider(songs.first.artworkKey).future),
      ),
    );
  }
  return shown;
});
