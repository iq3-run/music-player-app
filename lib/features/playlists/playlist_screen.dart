import 'dart:async';

import 'package:app_kit/app_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_player/core/name_dialog.dart';
import 'package:music_player/features/discover/similar_screen.dart';
import 'package:music_player/features/library/library_controller.dart';
import 'package:music_player/features/library/song_list_screen.dart';
import 'package:music_player/features/library/song_tile.dart';
import 'package:music_player/features/playback/mini_player.dart';
import 'package:music_player/features/playback/playback_controller.dart';
import 'package:music_player/features/playlists/add_songs_screen.dart';
import 'package:music_player/features/playlists/m3u.dart';
import 'package:music_player/features/playlists/playlist.dart';
import 'package:music_player/features/playlists/playlist_files.dart';
import 'package:music_player/features/playlists/playlists_controller.dart';
import 'package:music_player/features/sound/equalizer_sheet.dart';
import 'package:music_player/features/sound/profiles.dart';
import 'package:music_player/features/sound/sound_sheet.dart';
import 'package:song_audio/song_audio.dart';

enum _Action { rename, sound, equalizer, similar, export, delete }

class PlaylistScreen extends ConsumerWidget {
  const new(this.id, {super.key});

  final String id;

  Future<void> _run(
    BuildContext context,
    WidgetRef ref,
    _Action action,
    Playlist playlist,
    List<Song> songs,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final controller = ref.read(playlistsProvider.notifier);
    switch (action) {
      case .rename:
        final name = await askName(
          context,
          title: '名前を変える',
          initial: playlist.name,
        );
        if (name == null) return;
        await saveWithFeedback(messenger, () => controller.rename(id, name));
      case .sound:
        await showFormSheet(
          context,
          SoundSheet(only: PlaylistTarget(id), name: playlist.name),
        );
      case .equalizer:
        await showFormSheet(
          context,
          EqualizerSheet(only: PlaylistTarget(id), name: playlist.name),
        );
      case .similar:
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                SimilarScreen(title: '「${playlist.name}」に似た曲', seeds: songs),
          ),
        );
      case .export:
        final name = playlist.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
        var done = false;
        final worked = await saveWithFeedback(messenger, () async {
          done = await ref
              .read(playlistFilesProvider)
              .save('$name.m3u8', encodeM3u(songs));
        });
        if (worked && done) {
          messenger.showSnackBar(
            SnackBar(content: Text('${songs.length}曲を書き出しました')),
          );
        }
      case .delete:
        final index = ref
            .read(playlistsProvider)
            .requireValue
            .all
            .indexWhere((p) => p.id == id);
        Navigator.of(context).pop();
        await saveWithFeedback(
          messenger,
          () => controller.delete(id),
          message: '「${playlist.name}」を削除しました',
          undo: () => controller.put(playlist, index: index),
        );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlist = ref.watch(playlistsProvider).value?.find(id);
    // While leaving after deleting it.
    if (playlist == null) return const Scaffold();
    final library = ref.watch(libraryProvider).value;
    final songs = [for (final path in playlist.paths) ?library?.byPath[path]];
    final missing = playlist.paths.length - songs.length;
    final controller = ref.read(playlistsProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);

    void addSongs() =>
        Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => AddSongsScreen(id)));

    return Scaffold(
      appBar: AppBar(
        title: Text(playlist.name),
        actions: [
          IconButton(
            tooltip: '曲を追加',
            icon: const Icon(Icons.add),
            onPressed: addSongs,
          ),
          PopupMenuButton<_Action>(
            tooltip: 'プレイリストのメニュー',
            onSelected: (action) => _run(context, ref, action, playlist, songs),
            itemBuilder: (_) => [
              const PopupMenuItem(value: .rename, child: Text('名前を変える')),
              const PopupMenuItem(value: .sound, child: Text('速度・ピッチ')),
              const PopupMenuItem(value: .equalizer, child: Text('イコライザー')),
              PopupMenuItem(
                value: .similar,
                enabled: songs.isNotEmpty,
                child: const Text('似た曲を探す'),
              ),
              PopupMenuItem(
                value: .export,
                enabled: songs.isNotEmpty,
                child: const Text('ファイルに書き出す'),
              ),
              const PopupMenuItem(value: .delete, child: Text('削除')),
            ],
          ),
        ],
      ),
      body: ReorderableListView.builder(
        header: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (songs.isNotEmpty) SongListHeader(songs: songs, playlist: id),
            if (songs.isNotEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Text('長押ししたまま動かすと、並べ替えられます。'),
              ),
            if (songs.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('まだ曲がありません。', textAlign: TextAlign.center),
              ),
            if (songs.isEmpty)
              Center(
                child: FilledButton.icon(
                  onPressed: addSongs,
                  icon: const Icon(Icons.add),
                  label: const Text('曲を追加'),
                ),
              ),
            if (missing > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text('ほかの$missing曲は、この端末で見つかりません。'),
              ),
          ],
        ),
        padding: const EdgeInsets.only(bottom: 24),
        buildDefaultDragHandles: false,
        itemCount: songs.length,
        onReorderItem: (from, to) {
          final others = [...songs]..removeAt(from);
          unawaited(
            saveWithFeedback(
              messenger,
              () => controller.moveSong(
                id,
                songs[from].path,
                before: to < others.length ? others[to].path : null,
              ),
            ),
          );
        },
        itemBuilder: (context, i) {
          final song = songs[i];
          return ReorderableDelayedDragStartListener(
            key: ValueKey(song.path),
            index: i,
            child: SongTile(
              song,
              onTap: () => ref
                  .read(playbackProvider.notifier)
                  .playSongs(songs, start: i, playlist: id),
              onRemove: () => saveWithFeedback(
                messenger,
                () => controller.removeSong(id, song.path),
                message: '「${song.title}」を外しました',
                undo: () => controller.put(playlist),
              ),
            ),
          );
        },
      ),
      bottomNavigationBar: const MiniPlayer(),
    );
  }
}
