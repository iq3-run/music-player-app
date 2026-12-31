import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_player/core/format.dart';
import 'package:music_player/features/playback/playback_controller.dart';

class SoundSheet extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (speed, semitones) = ref.watch(
      playbackProvider.select((s) => (s.speed, s.semitones)),
    );
    final playback = ref.read(playbackProvider.notifier);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Setting(
          name: '速度',
          value: speed * 20,
          min: 10,
          max: 40,
          initial: 20,
          format: (v) => formatSpeed(v / 20),
          onChanged: (v) => playback.setSpeed(v / 20),
        ),
        _Setting(
          name: 'ピッチ（半音）',
          value: semitones.toDouble(),
          min: -12,
          max: 12,
          initial: 0,
          format: (v) => formatSemitones(v.round()),
          onChanged: (v) => playback.setPitch(v.round()),
        ),
        const Text('速度を変えても音の高さは変わらず、ピッチを変えても速さは変わりません。'),
      ],
    );
  }
}

/// Moves in whole steps.
class _Setting extends StatelessWidget {
  const new({
    required this.name,
    required this.value,
    required this.min,
    required this.max,
    required this.initial,
    required this.format,
    required this.onChanged,
  });

  final String name;
  final double value;
  final double min;
  final double max;
  final double initial;
  final String Function(double) format;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Row(
        children: [
          Expanded(child: Text(name)),
          Text(format(value), style: Theme.of(context).textTheme.titleMedium),
          TextButton(
            onPressed: value == initial ? null : () => onChanged(initial),
            child: const Text('戻す'),
          ),
        ],
      ),
      Row(
        children: [
          IconButton(
            tooltip: '$nameを下げる',
            icon: const Icon(Icons.remove),
            onPressed: value <= min
                ? null
                : () => onChanged(value.roundToDouble() - 1),
          ),
          Expanded(
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              divisions: (max - min).round(),
              semanticFormatterCallback: format,
              onChanged: (v) {
                if (v.round() != value.round()) onChanged(v.roundToDouble());
              },
            ),
          ),
          IconButton(
            tooltip: '$nameを上げる',
            icon: const Icon(Icons.add),
            onPressed: value >= max
                ? null
                : () => onChanged(value.roundToDouble() + 1),
          ),
        ],
      ),
    ],
  );
}
