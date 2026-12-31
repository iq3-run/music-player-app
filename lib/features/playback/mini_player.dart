import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_player/features/library/artwork.dart';
import 'package:music_player/features/playback/now_playing_screen.dart';
import 'package:music_player/features/playback/playback_controller.dart';

/// What is playing, at the bottom of every list. Takes no space if nothing
/// is loaded.
class MiniPlayer extends ConsumerWidget {
  const new({this.bottomSafeArea = true, super.key});

  final bool bottomSafeArea;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(playbackProvider);
    final song = state.song;
    if (song == null) return const SizedBox.shrink();
    final playback = ref.read(playbackProvider.notifier);
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: SafeArea(
        top: false,
        bottom: bottomSafeArea,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const _Progress(),
            ListTile(
              contentPadding: const EdgeInsets.only(left: 12, right: 4),
              leading: Artwork(song, size: 44),
              title: Text(
                song.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                state.failedTitle == null
                    ? song.artist ?? 'アーティスト不明'
                    : '「${state.failedTitle}」を再生できませんでした',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  fullscreenDialog: true,
                  builder: (_) => const NowPlayingScreen(),
                ),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: state.playing ? '一時停止' : '再生',
                    icon: Icon(state.playing ? Icons.pause : Icons.play_arrow),
                    onPressed: playback.toggle,
                  ),
                  IconButton(
                    tooltip: '次の曲',
                    icon: const Icon(Icons.skip_next),
                    onPressed: state.hasNext ? playback.next : null,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Progress extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final total =
        ref.watch(playbackProvider.select((s) => s.song?.duration)) ??
        Duration.zero;
    final position = ref.watch(positionProvider).value ?? Duration.zero;
    return ExcludeSemantics(
      child: LinearProgressIndicator(
        minHeight: 2,
        value: total == Duration.zero
            ? 0
            : (position.inMilliseconds / total.inMilliseconds).clamp(0, 1),
      ),
    );
  }
}
