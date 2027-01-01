import 'dart:async';

import 'package:app_kit/app_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_player/features/library/artwork.dart';
import 'package:music_player/features/library/library.dart';
import 'package:music_player/features/library/library_controller.dart';
import 'package:music_player/features/library/search_screen.dart';
import 'package:music_player/features/library/song_list_screen.dart';
import 'package:music_player/features/moved_songs/moved_songs_controller.dart';
import 'package:music_player/features/moved_songs/moved_songs_screen.dart';
import 'package:music_player/features/playback/mini_player.dart';
import 'package:music_player/features/playlists/playlists_tab.dart';
import 'package:music_player/features/settings/settings_controller.dart';
import 'package:music_player/features/settings/settings_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  int _tab = 0;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Songs may have been added, or the permission changed, meanwhile.
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    unawaited(_refresh());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      await ref.read(libraryProvider.notifier).refresh();
    } on Object catch (e) {
      debugPrint('Reading the songs failed: $e');
    }
  }

  void _open(Widget screen) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    ref.listen(followedMovesProvider, (_, moves) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(content: Text('移動した${moves.length}曲を、プレイリストなどに引き継ぎました')),
        );
    });
    return _page(context);
  }

  Widget _page(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(const ['曲', 'アルバム', 'アーティスト', 'プレイリスト'][_tab]),
      actions: [
        if (_tab == 0) const _OrderMenu(),
        IconButton(
          tooltip: '検索',
          icon: const Icon(Icons.search),
          onPressed: () => _open(const SearchScreen()),
        ),
        IconButton(
          tooltip: '設定',
          icon: const Icon(Icons.settings_outlined),
          onPressed: () => _open(const SettingsScreen()),
        ),
      ],
    ),
    body: AsyncBody(
      value: ref.watch(libraryProvider),
      builder: (library) => library.songs.isEmpty
          ? _NoSongs(allowed: library.allowed)
          : Column(
              children: [
                const MovedSongsBanner(),
                Expanded(
                  child: switch (_tab) {
                    0 => _SongsTab(library),
                    1 => _GroupsTab(
                      library.albums,
                      key: const ValueKey('albums'),
                    ),
                    2 => _GroupsTab(
                      library.artists,
                      key: const ValueKey('artists'),
                    ),
                    _ => PlaylistsTab(library),
                  },
                ),
              ],
            ),
    ),
    bottomNavigationBar: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const MiniPlayer(bottomSafeArea: false),
        NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (tab) => setState(() => _tab = tab),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.music_note), label: '曲'),
            NavigationDestination(
              icon: Icon(Icons.album_outlined),
              label: 'アルバム',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_outline),
              label: 'アーティスト',
            ),
            NavigationDestination(
              icon: Icon(Icons.queue_music),
              label: 'プレイリスト',
            ),
          ],
        ),
      ],
    ),
  );
}

class _OrderMenu extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) => PopupMenuButton(
    tooltip: '並び順',
    icon: const Icon(Icons.sort),
    initialValue: ref.watch(settingsProvider).value?.order,
    onSelected: (order) => saveWithFeedback(
      ScaffoldMessenger.of(context),
      () => ref
          .read(settingsProvider.notifier)
          .edit((s) => s.copyWith(order: order)),
    ),
    itemBuilder: (_) => [
      for (final order in SongOrder.values)
        PopupMenuItem(value: order, child: Text(order.label)),
    ],
  );
}

class _SongsTab extends ConsumerWidget {
  const new(this.library);

  final Library library;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final order = ref.watch(settingsProvider).value?.order ?? SongOrder.title;
    final songs = library.ordered(order);
    return Scrollbar(
      child: SongList(
        songs: songs,
        header: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Row(
            spacing: 12,
            children: [
              Expanded(child: PlayButtons(songs)),
              Text('${songs.length}曲'),
            ],
          ),
        ),
      ),
    );
  }
}

class _GroupsTab extends StatelessWidget {
  const new(this.groups, {super.key});

  final List<SongGroup> groups;

  @override
  Widget build(BuildContext context) => groups.isEmpty
      ? const Center(child: Text('曲のタグに情報がありません。'))
      : ListView.builder(
          padding: const EdgeInsets.only(bottom: 24),
          itemCount: groups.length,
          itemBuilder: (context, i) {
            final group = groups[i];
            return ListTile(
              leading: Artwork(group.songs.first, size: 56),
              title: Text(
                group.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: group.subtitle == null
                  ? null
                  : Text(
                      group.subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => SongListScreen.group(group),
                ),
              ),
            );
          },
        );
}

class _NoSongs extends ConsumerStatefulWidget {
  const new({required this.allowed});

  final bool allowed;

  @override
  ConsumerState<_NoSongs> createState() => _NoSongsState();
}

class _NoSongsState extends ConsumerState<_NoSongs> {
  bool _refused = false;

  Future<void> _ask() async {
    var allowed = false;
    final worked = await saveWithFeedback(
      ScaffoldMessenger.of(context),
      () async =>
          allowed = await ref.read(libraryProvider.notifier).refresh(ask: true),
      failure: '曲を読み込めませんでした',
    );
    if (mounted) setState(() => _refused = worked && !allowed);
  }

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 16,
        children: [
          Text(
            widget.allowed
                ? '端末に曲がありません。\n曲のファイルを「Music」フォルダーなどに入れてください。'
                : _refused
                ? '曲を読み込めませんでした。\n許可を求める画面が出ないときは、端末の設定の「アプリ」から、\n'
                      'このアプリに「音楽とオーディオ」の権限を許可してください。'
                : '端末にある曲を再生します。\nはじめに、曲の読み込みを許可してください。',
            textAlign: TextAlign.center,
          ),
          FilledButton(
            onPressed: _ask,
            child: Text(widget.allowed ? '読み込み直す' : '曲を読み込む'),
          ),
        ],
      ),
    ),
  );
}
