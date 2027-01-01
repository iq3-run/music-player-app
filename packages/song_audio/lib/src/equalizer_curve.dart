import 'dart:math';

/// The change in dB at [hz], read from a curve of [points] (Hz to dB). Devices
/// have different bands; between the points, the curve is a straight line over
/// octaves, and beyond them it goes on level.
double gainAt(Map<double, double> points, double hz) {
  if (points.isEmpty) return 0;
  final known = points.keys.toList()..sort();
  if (hz <= known.first) return points[known.first]!;
  for (var i = 1; i < known.length; i++) {
    final (low, high) = (known[i - 1], known[i]);
    if (hz > high) continue;
    final part = log(hz / low) / log(high / low);
    return points[low]! + (points[high]! - points[low]!) * part;
  }
  return points[known.last]!;
}
