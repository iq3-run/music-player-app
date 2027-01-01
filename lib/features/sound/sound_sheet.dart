import 'package:app_kit/app_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_player/core/format.dart';
import 'package:music_player/features/library/library_controller.dart';
import 'package:music_player/features/playback/playback_controller.dart';
import 'package:music_player/features/playlists/playlists_controller.dart';
import 'package:music_player/features/sound/sound.dart';
import 'package:music_player/features/sound/sound_controller.dart';

final _playingTargetsProvider = Provider<List<SoundTarget>>(
  (ref) => soundTargets(
    ref.watch(playbackProvider.select((s) => s.queue.current)),
    library: ref.watch(libraryProvider).value,
    playlists: ref.watch(playlistsProvider).value,
  ),
);

/// Changes the sound of [only], or of whatever the playing song takes it from.
class SoundSheet extends ConsumerStatefulWidget {
  const new({this.only, this.title, super.key});

  final SoundTarget? only;
  final String? title;

  @override
  ConsumerState<SoundSheet> createState() => _SoundSheetState();
}

class _SoundSheetState extends ConsumerState<SoundSheet> {
  /// Kept as a type: the next song brings targets of its own.
  Type? _chosen;

  @override
  Widget build(BuildContext context) => AsyncBody(
    value: ref.watch(soundProvider),
    builder: (profiles) {
      final only = widget.only;
      final targets = only == null
          ? ref.watch(_playingTargetsProvider)
          : [only, const GeneralTarget()];
      final (active, _) = profiles.resolve(targets);
      final target =
          only ??
          targets.where((t) => t.runtimeType == _chosen).firstOrNull ??
          targets.firstWhere((t) => t.runtimeType == active.runtimeType);
      final own = profiles.of(target);
      // Starts from what it would sound like without an own setting.
      final (_, sound) = profiles.resolve(
        targets.sublist(targets.indexOf(target)),
      );
      final messenger = ScaffoldMessenger.of(context);
      Future<void> put(Sound? sound) => saveWithFeedback(
        messenger,
        () => ref.read(soundProvider.notifier).put(target, sound),
      );

      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Text(
            widget.title ?? '速度・ピッチ',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (only == null && targets.length > 1)
            Wrap(
              spacing: 8,
              children: [
                for (final t in targets)
                  ChoiceChip(
                    label: Text(
                      t is! GeneralTarget && profiles.of(t) != null
                          ? '${t.label}（設定あり）'
                          : t.label,
                    ),
                    selected: t == target,
                    onSelected: (_) => setState(() => _chosen = t.runtimeType),
                  ),
              ],
            ),
          Text(switch ((target, own)) {
            (GeneralTarget(), _) => '個別の設定がない曲に使います。',
            (_, null) => 'まだ設定がありません。下で変えると、${target.label}だけの設定になります。',
            _ => '${target.label}だけの設定です。',
          }),
          if (only == null &&
              targets.indexOf(target) >
                  targets.indexWhere(
                    (t) => t.runtimeType == active.runtimeType,
                  ))
            Text('今は「${active.label}」の設定で再生しています。'),
          _Setting(
            name: '速度',
            value: sound.speed * 20,
            min: 10,
            max: 40,
            initial: 20,
            format: (v) => formatSpeed(v / 20),
            onChanged: (v) => put(sound.copyWith(speed: v / 20)),
          ),
          _Setting(
            name: 'ピッチ（半音）',
            value: sound.semitones.toDouble(),
            min: -12,
            max: 12,
            initial: 0,
            format: (v) => formatSemitones(v.round()),
            onChanged: (v) => put(sound.copyWith(semitones: v.round())),
          ),
          if (own != null && target is! GeneralTarget)
            OutlinedButton(
              onPressed: () => put(null),
              child: Text('${target.label}の設定を消す'),
            ),
          const Text('速度を変えても音の高さは変わらず、ピッチを変えても速さは変わりません。'),
        ],
      );
    },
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
