import 'dart:async';

import 'package:app_kit/app_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_player/features/playlists/name_dialog.dart';
import 'package:music_player/features/playlists/playlists_controller.dart';
import 'package:song_audio/song_audio.dart';

Future<void> showAddToPlaylist(BuildContext page, List<Song> songs) =>
    showModalBottomSheet<void>(
      context: page,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _AddToPlaylist(songs, page: page),
    );

class _AddToPlaylist extends ConsumerWidget {
  const new(this.songs, {required this.page});

  final List<Song> songs;
  final BuildContext page;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlists = ref.watch(playlistsProvider).value?.all ?? const [];
    final controller = ref.read(playlistsProvider.notifier);
    final messenger = ScaffoldMessenger.of(page);
    final paths = [for (final s in songs) s.path];
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.add),
            title: const Text('新しいプレイリスト'),
            onTap: () async {
              Navigator.of(context).pop();
              final name = await askPlaylistName(page, title: '新しいプレイリスト');
              if (name == null) return;
              await saveWithFeedback(
                messenger,
                () => controller.create(name, paths),
                message: 'プレイリスト「$name」を作りました',
              );
            },
          ),
          for (final p in playlists)
            ListTile(
              leading: const Icon(Icons.queue_music),
              title: Text(p.name),
              subtitle: Text(
                p.paths.toSet().containsAll(paths)
                    ? '追加済み'
                    : '${p.paths.length}曲',
              ),
              enabled: !p.paths.toSet().containsAll(paths),
              onTap: () {
                Navigator.of(context).pop();
                unawaited(
                  saveWithFeedback(
                    messenger,
                    () => controller.addSongs(p.id, paths),
                    message: '「${p.name}」に追加しました',
                  ),
                );
              },
            ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}
