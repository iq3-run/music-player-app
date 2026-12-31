import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_player/features/library/song_tile.dart';
import 'package:music_player/features/playback/playback_controller.dart';
import 'package:music_player/features/playlists/add_to_playlist_sheet.dart';

const _tileHeight = 72.0;

class QueueScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<QueueScreen> createState() => _QueueScreenState();
}

class _QueueScreenState extends ConsumerState<QueueScreen> {
  /// Opens with the song before the current one on top.
  late final _scroll = ScrollController(
    initialScrollOffset:
        _tileHeight *
        (ref.read(playbackProvider).queue.index - 1).clamp(0, 1 << 20),
  );

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final queue = ref.watch(playbackProvider.select((s) => s.queue));
    final playback = ref.read(playbackProvider.notifier);
    return Scaffold(
      appBar: AppBar(
        title: Text('再生リスト（${queue.entries.length}曲）'),
        actions: [
          IconButton(
            tooltip: 'プレイリストに追加',
            icon: const Icon(Icons.playlist_add),
            onPressed: queue.entries.isEmpty
                ? null
                : () => showAddToPlaylist(context, [
                    for (final e in queue.entries) e.song,
                  ]),
          ),
          IconButton(
            tooltip: '再生中の曲だけ残す',
            icon: const Icon(Icons.clear_all),
            onPressed: queue.entries.length < 2 ? null : playback.clearOthers,
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text('長押ししたまま動かすと並べ替え、横に払うと外せます。'),
          ),
          Expanded(
            child: ReorderableListView.builder(
              scrollController: _scroll,
              itemExtent: _tileHeight,
              buildDefaultDragHandles: false,
              itemCount: queue.entries.length,
              onReorderItem: playback.move,
              itemBuilder: (context, i) {
                final entry = queue.entries[i];
                return ReorderableDelayedDragStartListener(
                  key: ValueKey(entry.id),
                  index: i,
                  child: Dismissible(
                    key: ValueKey(entry.id),
                    background: ColoredBox(
                      color: Theme.of(context).colorScheme.errorContainer,
                    ),
                    onDismissed: (_) => playback.removeAt(i),
                    child: Opacity(
                      opacity: i < queue.index ? 0.6 : 1,
                      child: SongTile(
                        entry.song,
                        onTap: () async {
                          await playback.jumpTo(i);
                          await playback.play();
                        },
                        trailing: IconButton(
                          tooltip: '「${entry.song.title}」を外す',
                          icon: const Icon(Icons.close),
                          onPressed: () => playback.removeAt(i),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
