import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_player/features/playback/playback_controller.dart';

const _choices = [15, 30, 45, 60, 90];

class SleepSheet extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (at, afterSong) = ref.watch(
      playbackProvider.select((s) => (s.sleepAt, s.sleepAfterSong)),
    );
    final playback = ref.read(playbackProvider.notifier);
    void choose(VoidCallback action) {
      action();
      Navigator.of(context).pop();
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Text('スリープタイマー', style: Theme.of(context).textTheme.titleMedium),
        Text(
          at != null
              ? '${at.hour}:${at.minute.toString().padLeft(2, '0')}に止まります。'
              : afterSong
              ? 'この曲が終わると止まります。'
              : '決めた時間がたつと、自動で一時停止します。',
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final minutes in _choices)
              ActionChip(
                label: Text('$minutes分'),
                onPressed: () =>
                    choose(() => playback.sleepIn(Duration(minutes: minutes))),
              ),
            ActionChip(
              label: const Text('この曲の終わりまで'),
              onPressed: () => choose(playback.sleepAfterSong),
            ),
          ],
        ),
        if (at != null || afterSong)
          OutlinedButton(
            onPressed: () => choose(playback.cancelSleep),
            child: const Text('タイマーを取り消す'),
          ),
      ],
    );
  }
}
