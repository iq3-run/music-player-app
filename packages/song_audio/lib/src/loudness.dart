import 'dart:math';

import 'package:meta/meta.dart';

/// How loud a song is as a whole.
@immutable
class Loudness {
  const new({required this.lufs, required this.peakDb});

  /// All songs of an album as if they were one. Their loudness is averaged by
  /// its energy, a close estimate of measuring them in one go.
  factory ofAlbum(Iterable<({Loudness loudness, Duration duration})> songs) {
    var energy = 0.0;
    var time = 0;
    double? peak;
    for (final (:loudness, :duration) in songs) {
      if (loudness.peakDb case final p?) peak = max(peak ?? p, p);
      // Silence does not count, as within a song.
      if (loudness.lufs case final lufs?) {
        energy += duration.inMilliseconds * pow(10, lufs / 10);
        time += duration.inMilliseconds;
      }
    }
    return Loudness(
      lufs: time == 0 ? null : 10 * log(energy / time) / ln10,
      peakDb: peak,
    );
  }

  /// Integrated loudness after ITU-R BS.1770; null if the song is silent.
  final double? lufs;

  /// The highest sample, relative to full scale.
  final double? peakDb;

  /// The change in dB that brings the song to [targetLufs]. A quiet song is
  /// raised only as far as its peaks leave room, so that nothing distorts.
  double gainFor(double targetLufs) {
    final lufs = this.lufs;
    if (lufs == null) return 0;
    final wanted = targetLufs - lufs;
    if (wanted <= 0) return max(wanted, -_maxChange);
    final room = max(0, _ceilingDb - (peakDb ?? 0)).toDouble();
    return min(wanted, min(room, _maxChange));
  }

  /// Leaves room for peaks between the samples.
  static const _ceilingDb = -1.0;

  /// Beyond this, a measurement is more likely to be odd than the song.
  static const _maxChange = 24.0;
}
