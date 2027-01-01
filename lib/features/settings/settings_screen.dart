import 'package:app_kit/app_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_player/features/backup/backup_tiles.dart';
import 'package:music_player/features/library/library_controller.dart';
import 'package:music_player/features/loudness/loudness_controller.dart';
import 'package:music_player/features/settings/settings_controller.dart';

/// In seconds.
const _crossfades = [0, 3, 6, 10];

class SettingsScreen extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messenger = ScaffoldMessenger.of(context);
    Future<void> edit(Settings Function(Settings) change) => saveWithFeedback(
      messenger,
      () => ref.read(settingsProvider.notifier).edit(change),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('設定')),
      body: AsyncBody(
        value: ref.watch(settingsProvider),
        builder: (settings) => ContentList(
          children: [
            const SectionTitle('音量'),
            SwitchListTile(
              title: const Text('音量を揃える'),
              subtitle: const Text('曲を分析して、同じくらいの大きさに聞こえるように調整します。'),
              value: settings.levelVolume,
              onChanged: (on) => edit((s) => s.copyWith(levelVolume: on)),
            ),
            if (settings.levelVolume) ...[
              RadioGroup<LevelingUnit>(
                groupValue: settings.levelingUnit,
                onChanged: (unit) =>
                    edit((s) => s.copyWith(levelingUnit: unit)),
                child: Column(
                  children: [
                    for (final unit in LevelingUnit.values)
                      RadioListTile(
                        value: unit,
                        title: Text(unit.label),
                        subtitle: Text(unit.description),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: SegmentedButton<LoudnessTarget>(
                  segments: [
                    for (final t in LoudnessTarget.values)
                      ButtonSegment(value: t, label: Text(t.label)),
                  ],
                  selected: {settings.target},
                  onSelectionChanged: (chosen) =>
                      edit((s) => s.copyWith(target: chosen.single)),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  '「控えめ」にするほど、よく揃います。もともと小さい曲は、音割れしない範囲でしか上げられないためです。',
                ),
              ),
              const _MeasuringStatus(),
            ],
            const SectionTitle('曲のつなぎ'),
            const ListTile(
              title: Text('曲を重ねる（クロスフェード）'),
              subtitle: Text('曲の終わりと、次の曲の始まりを重ねます。アルバムを順番に聴いているときは重ねません。'),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: SegmentedButton<int>(
                showSelectedIcon: false,
                segments: [
                  for (final seconds in _crossfades)
                    ButtonSegment(
                      value: seconds,
                      label: Text(seconds == 0 ? 'なし' : '$seconds秒'),
                    ),
                ],
                selected: {settings.crossfade.inSeconds},
                onSelectionChanged: (chosen) => edit(
                  (s) =>
                      s.copyWith(crossfade: Duration(seconds: chosen.single)),
                ),
              ),
            ),
            const SectionTitle('車'),
            SwitchListTile(
              title: const Text('Android Autoで使う'),
              subtitle: const Text(
                '車の画面から曲を選べるようにします。オンの間は、この端末のほかのアプリも、'
                '曲名やプレイリストの名前、ジャケットなどを読めるようになります。',
              ),
              value: settings.androidAuto,
              onChanged: (on) => edit((s) => s.copyWith(androidAuto: on)),
            ),
            const SectionTitle('曲'),
            ListTile(
              title: const Text('端末の曲を読み込み直す'),
              subtitle: const Text('アプリを開いたときにも自動で読み込みます。'),
              onTap: () async {
                final allowed = await saveWithFeedback(
                  messenger,
                  () => ref.read(libraryProvider.notifier).refresh(ask: true),
                  failure: '曲を読み込めませんでした',
                );
                final count = ref.read(libraryProvider).value?.songs.length;
                if (allowed) {
                  messenger
                    ..clearSnackBars()
                    ..showSnackBar(
                      SnackBar(content: Text('${count ?? 0}曲を読み込みました')),
                    );
                }
              },
            ),
            const SectionTitle('バックアップ'),
            const BackupTiles(),
          ],
        ),
      ),
    );
  }
}

class _MeasuringStatus extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final remaining = ref.watch(loudnessProvider).value?.remaining ?? 0;
    final total = ref.watch(libraryProvider).value?.songs.length ?? 0;
    return ListTile(
      title: Text(remaining == 0 ? 'すべての曲を分析しました' : '曲を分析しています'),
      subtitle: remaining == 0 || total == 0
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Text('残り$remaining曲。再生する曲から順に進めます。'),
                LinearProgressIndicator(value: 1 - remaining / total),
              ],
            ),
    );
  }
}
