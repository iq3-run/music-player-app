import 'package:material_ui/material_ui.dart';
import 'package:music_player/core/format.dart';
import 'package:music_player/features/sound/profiles.dart';
import 'package:music_player/features/sound/profiles_sheet.dart';
import 'package:music_player/features/sound/sound_controller.dart';

/// The speed and pitch of [only], or of what is playing.
class SoundSheet extends StatelessWidget {
  const new({this.only, this.name, super.key});

  final SoundTarget? only;
  final String? name;

  @override
  Widget build(BuildContext context) => ProfilesSheet(
    provider: soundProvider,
    only: only,
    title: name == null ? '速度・ピッチ' : '「$name」の速度・ピッチ',
    editor: (sound, onChanged) => [
      _Setting(
        name: '速度',
        value: sound.speed * 20,
        min: 10,
        max: 40,
        initial: 20,
        format: (v) => formatSpeed(v / 20),
        onChanged: (v) => onChanged(sound.copyWith(speed: v / 20)),
      ),
      _Setting(
        name: 'ピッチ（半音）',
        value: sound.semitones.toDouble(),
        min: -12,
        max: 12,
        initial: 0,
        format: (v) => formatSigned(v.round()),
        onChanged: (v) => onChanged(sound.copyWith(semitones: v.round())),
      ),
      const Text('速度を変えても音の高さは変わらず、ピッチを変えても速さは変わりません。'),
    ],
  );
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
