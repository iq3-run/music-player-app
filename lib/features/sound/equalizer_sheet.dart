import 'package:app_kit/app_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_player/core/format.dart';
import 'package:music_player/core/name_dialog.dart';
import 'package:music_player/features/settings/settings_controller.dart';
import 'package:music_player/features/sound/equalizer.dart';
import 'package:music_player/features/sound/equalizer_controller.dart';
import 'package:music_player/features/sound/profiles.dart';
import 'package:music_player/features/sound/profiles_sheet.dart';

/// The equalizer of [only], or of what is playing.
class EqualizerSheet extends StatelessWidget {
  const new({this.only, this.name, super.key});

  final SoundTarget? only;
  final String? name;

  @override
  Widget build(BuildContext context) => ProfilesSheet(
    provider: equalizerProvider,
    only: only,
    title: name == null ? 'イコライザー' : '「$name」のイコライザー',
    editor: (equalizer, onChanged) => [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('イコライザーを使う'),
        value: equalizer.on,
        onChanged: (on) => onChanged(equalizer.copyWith(on: on)),
      ),
      if (equalizer.on) ...[
        _Presets(
          equalizer.gains,
          onChanged: (gains) => onChanged(equalizer.copyWith(gains: gains)),
        ),
        for (final (i, hz) in Equalizer.frequencies.indexed)
          _Band(
            hz,
            equalizer.gains[i],
            onChanged: (gain) => onChanged(
              equalizer.copyWith(gains: [...equalizer.gains]..[i] = gain),
            ),
          ),
        const Text('音割れを防ぐため、最も強めた分だけ全体の音量を下げます。'),
      ],
    ],
  );
}

class _Presets extends ConsumerWidget {
  const new(this.gains, {required this.onChanged});

  final List<int> gains;
  final ValueChanged<List<int>> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final own = ref.watch(settingsProvider).value?.equalizerPresets ?? const [];
    final settings = ref.read(settingsProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    Future<void> save(List<EqualizerPreset> presets) =>
        settings.edit((s) => s.copyWith(equalizerPresets: presets));
    bool chosen(EqualizerPreset p) => listEquals(p.gains, gains);

    return Wrap(
      spacing: 8,
      children: [
        for (final p in equalizerPresets)
          ChoiceChip(
            label: Text(p.name),
            selected: chosen(p),
            onSelected: (_) => onChanged(p.gains),
          ),
        for (final p in own)
          InputChip(
            label: Text(p.name),
            selected: chosen(p),
            onSelected: (_) => onChanged(p.gains),
            deleteButtonTooltipMessage: '「${p.name}」を消す',
            onDeleted: () async {
              if (!await confirm(
                context,
                title: '「${p.name}」を消しますか？',
                message: 'この設定を使っている曲などの音は変わりません。',
                action: '消す',
              )) {
                return;
              }
              await saveWithFeedback(
                messenger,
                () => save([
                  for (final o in own)
                    if (o.name != p.name) o,
                ]),
              );
            },
          ),
        if (![...equalizerPresets, ...own].any(chosen))
          ActionChip(
            avatar: const Icon(Icons.add),
            label: const Text('名前をつけて保存'),
            onPressed: () async {
              final name = await askName(context, title: 'イコライザーの設定を保存');
              if (name == null) return;
              await saveWithFeedback(
                messenger,
                () => save([
                  for (final o in own)
                    if (o.name != name) o,
                  (name: name, gains: gains),
                ]),
              );
            },
          ),
      ],
    );
  }
}

class _Band extends StatelessWidget {
  const new(this.hz, this.gain, {required this.onChanged});

  final double hz;
  final int gain;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Row(
      children: [
        SizedBox(width: 72, child: Text(formatFrequency(hz))),
        Expanded(
          child: Slider(
            value: gain.toDouble(),
            min: -Equalizer.maxGain.toDouble(),
            max: Equalizer.maxGain.toDouble(),
            divisions: Equalizer.maxGain * 2,
            semanticFormatterCallback: (v) => '${formatSigned(v.round())}デシベル',
            onChanged: (v) {
              if (v.round() != gain) onChanged(v.round());
            },
          ),
        ),
        SizedBox(
          width: 36,
          child: Text(formatSigned(gain), textAlign: TextAlign.end),
        ),
      ],
    ),
  );
}
