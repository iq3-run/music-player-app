import 'dart:async';

import 'package:app_kit/app_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_player/core/name_dialog.dart';
import 'package:music_player/features/discover/similar_screen.dart';
import 'package:music_player/features/library/artwork.dart';
import 'package:music_player/features/library/library.dart';
import 'package:music_player/features/library/song_list_screen.dart';
import 'package:music_player/features/playback/play_history.dart';
import 'package:music_player/features/playlists/m3u.dart';
import 'package:music_player/features/playlists/playlist_files.dart';
import 'package:music_player/features/playlists/playlist_screen.dart';
import 'package:music_player/features/playlists/playlists_controller.dart';
import 'package:music_player/features/record/record_screen.dart';
import 'package:song_audio/song_audio.dart';

const _autoLength = 100;

class PlaylistsTab extends ConsumerWidget {
  const new(this.library, {super.key});

  final Library library;

  List<Song> _songs(Iterable<String> paths) => [
    for (final path in paths) ?library.byPath[path],
  ];

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final name = await askName(context, title: '新しいプレイリスト');
    if (name == null) return;
    await saveWithFeedback(
      messenger,
      () => ref.read(playlistsProvider.notifier).create(name),
    );
  }

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    void tell(String text) => messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(text)));

    final M3uResult result;
    final String name;
    try {
      final file = await ref.read(playlistFilesProvider).pick();
      if (file == null) return;
      result = decodeM3u(file.bytes, library);
      name = file.name.replaceFirst(RegExp(r'\.m3u8?$'), '');
    } on Object catch (e) {
      debugPrint('Import failed: $e');
      return tell('ファイルを読み込めませんでした');
    }
    if (result.songs.isEmpty) {
      return tell('この端末にある曲が見つかりませんでした。M3U形式のファイルを選んでください');
    }
    final saved = await saveWithFeedback(
      messenger,
      () => ref.read(playlistsProvider.notifier).create(name, [
        for (final s in result.songs) s.path,
      ]),
      message: '「$name」を取り込みました（${result.songs.length}曲）',
    );
    if (saved && result.missing.isNotEmpty && context.mounted) {
      await showDialog<void>(
        context: context,
        builder: (context) => _MissingSongs(name, result),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(playHistoryProvider).value ?? const PlayHistory();
    return AsyncBody(
      value: ref.watch(playlistsProvider),
      builder: (playlists) {
        final favorites = _songs(playlists.favorites);
        final recent = _songs(history.recent).take(_autoLength).toList();
        final most = _songs(history.mostPlayed).take(_autoLength).toList();
        final added = library
            .ordered(SongOrder.added)
            .take(_autoLength)
            .toList();
        void open(Widget screen) =>
            Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => screen));
        Widget auto(IconData icon, String title, List<Song> songs) => ListTile(
          leading: Icon(icon),
          title: Text(title),
          subtitle: Text('${songs.length}曲'),
          onTap: () => open(SongListScreen(title: title, songs: songs)),
        );
        final seeds = favorites.isEmpty ? most.take(20).toList() : favorites;

        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            auto(Icons.favorite_outline, 'お気に入り', favorites),
            ListTile(
              leading: const Icon(Icons.auto_awesome_outlined),
              title: const Text('おすすめ'),
              subtitle: Text(
                favorites.isEmpty && most.isNotEmpty
                    ? 'よく聴く曲に似た曲'
                    : 'お気に入りに似た曲',
              ),
              onTap: () => open(SimilarScreen(title: 'おすすめ', seeds: seeds)),
            ),
            auto(Icons.trending_up, 'よく聴く曲', most),
            auto(Icons.history, '最近聴いた曲', recent),
            ListTile(
              leading: const Icon(Icons.bar_chart),
              title: const Text('再生の記録'),
              subtitle: const Text('月や年ごとの回数と、よく聴いた曲'),
              onTap: () => open(const RecordScreen()),
            ),
            auto(Icons.fiber_new_outlined, '最近追加した曲', added),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 4, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'プレイリスト',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: 'ファイルから取り込む',
                    icon: const Icon(Icons.file_open_outlined),
                    onPressed: () => _import(context, ref),
                  ),
                  IconButton(
                    tooltip: '新しいプレイリスト',
                    icon: const Icon(Icons.add),
                    onPressed: () => _create(context, ref),
                  ),
                ],
              ),
            ),
            if (playlists.all.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('まだありません。右上の＋から作るか、M3U形式のファイルを取り込めます。'),
              ),
            for (final p in playlists.all)
              ListTile(
                leading: Artwork(_songs(p.paths).firstOrNull, size: 48),
                title: Text(
                  p.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text('${p.paths.length}曲'),
                onTap: () => open(PlaylistScreen(p.id)),
              ),
          ],
        );
      },
    );
  }
}

class _MissingSongs extends StatelessWidget {
  const new(this.name, this.result);

  final String name;
  final M3uResult result;

  String get _rest =>
      result.missing.length > 30 ? '\nほか${result.missing.length - 30}曲' : '';

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('${result.missing.length}曲は取り込めませんでした'),
    content: SingleChildScrollView(
      child: Text(
        'この端末で見つからなかった曲です。\n\n'
        '${result.missing.take(30).map((m) => '・$m').join('\n')}'
        '$_rest',
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('閉じる'),
      ),
    ],
  );
}
