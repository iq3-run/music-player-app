import 'dart:async';
import 'dart:math';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:song_audio/src/equalizer_curve.dart';

/// Something to play. The id tells entries of the same song apart.
typedef PlayerItem = ({String id, Uri uri});

enum PlayerRepeat { off, all, one }

/// Plays a list of songs without gaps between them. For a single song, pass a
/// list of one.
abstract interface class SongPlayer {
  /// Replaces everything, and stays paused or playing as it was. Returns the
  /// length of the current song if the file tells.
  Future<Duration?> load(
    List<PlayerItem> items, {
    int index = 0,
    Duration position = Duration.zero,
  });

  /// Replaces everything but the current song, which plays on untouched.
  Future<void> replaceOthers({
    required List<PlayerItem> before,
    required List<PlayerItem> after,
  });

  /// Starts over if the end was reached.
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position, {int? index});
  Future<void> setRepeat(PlayerRepeat repeat);

  /// Changes the speed but not the pitch.
  Future<void> setSpeed(double speed);

  /// Changes the pitch but not the speed.
  Future<void> setPitch(double semitones);

  /// Raises or lowers the volume of what is playing. Raising a song beyond
  /// its headroom distorts it.
  Future<void> setGain(double db);

  /// Shapes the sound after a curve of Hz to dB; with null, leaves it as it is.
  /// What it raises needs headroom too, see [setGain].
  Future<void> setEqualizer(Map<double, double>? curve);

  Duration get position;
  Stream<Duration> get positions;

  /// The id of the current item, whenever it changes.
  Stream<String> get currentIds;

  /// False again once the end is reached.
  Stream<bool> get playing;

  /// Songs that could not be played.
  Stream<Object> get errors;
  Future<void> dispose();
}

class JustAudioSongPlayer implements SongPlayer {
  new() {
    // At the end, just_audio still counts as playing, and would start to
    // sound again on the next seek.
    _stopAtEnd = _player.processingStateStream
        .where((s) => s == ProcessingState.completed)
        .listen((_) => _player.pause());
  }

  // ExoPlayer can only lower the volume by itself.
  final _booster = AndroidLoudnessEnhancer();
  final _equalizer = AndroidEqualizer();
  Map<double, double>? _curve;
  late final AudioPlayer _player = AudioPlayer(
    audioPipeline: AudioPipeline(androidAudioEffects: [_equalizer, _booster]),
  );

  late final StreamSubscription<void> _stopAtEnd;

  static AudioSource _source(PlayerItem item) =>
      AudioSource.uri(item.uri, tag: item.id);

  @override
  Future<Duration?> load(
    List<PlayerItem> items, {
    int index = 0,
    Duration position = Duration.zero,
  }) async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
    try {
      return await _player.setAudioSources(
        [for (final item in items) _source(item)],
        initialIndex: items.isEmpty ? null : index,
        initialPosition: position,
      );
    } on PlayerInterruptedException {
      // A later load took over.
      return null;
    }
  }

  @override
  Future<void> replaceOthers({
    required List<PlayerItem> before,
    required List<PlayerItem> after,
  }) async {
    final current = _player.currentIndex;
    if (current == null) return;
    // From the end, so that the indices of what comes first stay valid.
    final length = _player.audioSources.length;
    if (current + 1 < length) {
      await _player.removeAudioSourceRange(current + 1, length);
    }
    if (current > 0) await _player.removeAudioSourceRange(0, current);
    if (after.isNotEmpty) {
      await _player.addAudioSources([for (final i in after) _source(i)]);
    }
    if (before.isNotEmpty) {
      await _player.insertAudioSources(0, [for (final i in before) _source(i)]);
    }
  }

  @override
  Future<void> play() async {
    if (_player.processingState == ProcessingState.completed) {
      await _player.seek(null, index: 0);
    }
    // Its future only completes when playback ends.
    unawaited(_player.play());
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position, {int? index}) =>
      _player.seek(position, index: index);

  @override
  Future<void> setRepeat(PlayerRepeat repeat) =>
      _player.setLoopMode(switch (repeat) {
        .off => LoopMode.off,
        .all => LoopMode.all,
        .one => LoopMode.one,
      });

  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed);

  @override
  Future<void> setPitch(double semitones) =>
      _player.setPitch(pow(2, semitones / 12).toDouble());

  @override
  Future<void> setGain(double db) async {
    await _player.setVolume(db < 0 ? pow(10, db / 20).toDouble() : 1);
    try {
      await _booster.setTargetGain(max(0, db));
      await _booster.setEnabled(db > 0);
    } on Object catch (e) {
      // Some devices lack the effect; quiet songs then stay quiet.
      debugPrint('Raising the volume failed: $e');
    }
  }

  @override
  Future<void> setEqualizer(Map<double, double>? curve) async {
    _curve = curve;
    await _equalizer.setEnabled(curve != null);
    if (curve == null) return;
    // The bands are known only once something is loaded: don't wait for them.
    unawaited(
      _equalizer.parameters
          .then(_setBands)
          .catchError((Object e) => debugPrint('Equalizer not set: $e')),
    );
  }

  Future<void> _setBands(AndroidEqualizerParameters device) async {
    for (final band in device.bands) {
      // The curve may have changed meanwhile.
      final curve = _curve;
      if (curve == null) return;
      final gain = gainAt(curve, band.centerFrequency);
      await band.setGain(gain.clamp(device.minDecibels, device.maxDecibels));
    }
  }

  @override
  Duration get position => _player.position;

  @override
  Stream<Duration> get positions =>
      _player.createPositionStream(minPeriod: const Duration(milliseconds: 30));

  @override
  Stream<String> get currentIds => _player.sequenceStateStream
      .map((s) => s.currentSource?.tag as String?)
      .where((id) => id != null)
      .cast<String>()
      .distinct();

  @override
  Stream<bool> get playing => _player.playerStateStream
      .map((s) => s.playing && s.processingState != ProcessingState.completed)
      .distinct();

  @override
  Stream<Object> get errors => _player.errorStream;

  @override
  Future<void> dispose() async {
    await _stopAtEnd.cancel();
    await _player.dispose();
  }
}
