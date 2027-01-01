/// e.g. `3:05`, `1:02:09`.
String formatClock(Duration d) {
  final total = d.isNegative ? 0 : d.inSeconds;
  String two(int n) => n.toString().padLeft(2, '0');
  final hours = total ~/ 3600;
  final minutes = total ~/ 60 % 60;
  return hours > 0
      ? '$hours:${two(minutes)}:${two(total % 60)}'
      : '$minutes:${two(total % 60)}';
}

/// e.g. `1.25倍`, `1倍`.
String formatSpeed(double speed) =>
    '${speed.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')}倍';

/// e.g. `+2`, `±0`, `-1`.
String formatSigned(int n) => n == 0 ? '±0' : (n > 0 ? '+$n' : '$n');

/// e.g. `60 Hz`, `3.6 kHz`.
String formatFrequency(double hz) => hz < 1000
    ? '${hz.round()} Hz'
    : '${(hz / 1000).toStringAsFixed(1).replaceFirst('.0', '')} kHz';
