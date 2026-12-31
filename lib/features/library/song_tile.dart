import 'dart:async';

import 'package:app_kit/app_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_player/core/format.dart';
import 'package:music_player/features/discover/similar_screen.dart';
import 'package:music_player/features/library/artwork.dart';
import 'package:music_player/features/library/library_controller.dart';
import 'package:music_player/features/library/song_list_screen.dart';
import 'package:music_player/features/playback/playback_controller.dart';
import 'package:music_player/features/playlists/add_to_playlist_sheet.dart';
import 'package:music_player/features/playlists/playlists_controller.dart';
import 'package:song_audio/song_audio.dart';

class SongTile extends ConsumerWidget {
  const new(
    this.song, {
    required this.onTap,
    this.trailing,
    this.onRemove,
    super.key,
  });

  final Song song;
  final VoidCallback onTap;
  final Widget? trailing;

  /// Adds "remove from this playlist" to the menu.
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final current = ref.watch(
      playbackProvider.select((s) => s.song?.path == song.path),
    );
    return ListTile(
      contentPadding: const EdgeInsets.only(left: 16, right: 4),
      leading: Artwork(song, size: 48),
      title: Text(
        song.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: current
            ? TextStyle(color: colors.primary, fontWeight: FontWeight.bold)
            : null,
      ),
      subtitle: Text(
        '${song.artist ?? 'アーティスト不明'}・${formatClock(song.duration)}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      selected: current,
      onTap: onTap,
      trailing:
          trailing ??
          IconButton(
            tooltip: '「${song.title}」のメニュー',
            icon: const Icon(Icons.more_vert),
            onPressed: () => showSongMenu(context, song, onRemove: onRemove),
          ),
    );
  }
}

Future<void> showSongMenu(
  BuildContext context,
  Song song, {
  VoidCallback? onRemove,
}) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (sheet) => _SongMenu(song, page: context, onRemove: onRemove),
);

class _SongMenu extends ConsumerWidget {
  const new(this.song, {required this.page, this.onRemove});

  final Song song;

  /// Outlives the menu.
  final BuildContext page;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = ref.read(playbackProvider.notifier);
    final favorite =
        ref.watch(playlistsProvider).value?.favorites.contains(song.path) ??
        false;
    final library = ref.watch(libraryProvider).value;
    final album = library?.albumOf(song);
    final artist = library?.artistOf(song);

    Widget item(IconData icon, String text, VoidCallback action) => ListTile(
      leading: Icon(icon),
      title: Text(text),
      onTap: () {
        Navigator.of(context).pop();
        action();
      },
    );
    void open(Widget screen) =>
        Navigator.of(page)
            .push(MaterialPageRoute<void>(builder: (_) => screen));
    final messenger = ScaffoldMessenger.of(page);

    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: Artwork(song, size: 48),
            title: Text(song.title),
            subtitle: Text(
              [?song.artist, ?song.album].join('・'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const Divider(),
          item(
            Icons.playlist_play,
            '次に再生',
            () => saveWithFeedback(
              messenger,
              () => playback.enqueue([song], next: true),
              message: '次に「${song.title}」を再生します',
            ),
          ),
          item(
            Icons.queue_music,
            '再生リストの最後に追加',
            () => saveWithFeedback(
              messenger,
              () => playback.enqueue([song], next: false),
              message: '再生リストに「${song.title}」を追加しました',
            ),
          ),
          item(
            favorite ? Icons.favorite : Icons.favorite_border,
            favorite ? 'お気に入りから外す' : 'お気に入りに追加',
            () => saveWithFeedback(
              messenger,
              () => ref
                  .read(playlistsProvider.notifier)
                  .toggleFavorite(song.path),
            ),
          ),
          item(
            Icons.playlist_add,
            'プレイリストに追加',
            () => showAddToPlaylist(page, [song]),
          ),
          item(
            Icons.auto_awesome_outlined,
            '似た曲を探す',
            () => open(
              SimilarScreen(title: '「${song.title}」に似た曲', seeds: [song]),
            ),
          ),
          if (album != null)
            item(
              Icons.album_outlined,
              'アルバムを開く',
              () => open(SongListScreen.group(album)),
            ),
          if (artist != null)
            item(
              Icons.person_outline,
              'アーティストを開く',
              () => open(SongListScreen.group(artist)),
            ),
          if (onRemove != null)
            item(Icons.playlist_remove, 'このプレイリストから外す', onRemove!),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}
