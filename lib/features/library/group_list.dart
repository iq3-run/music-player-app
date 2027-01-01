import 'package:app_kit/app_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_player/features/library/artwork.dart';
import 'package:music_player/features/library/library.dart';
import 'package:music_player/features/library/library_controller.dart';
import 'package:music_player/features/library/song_list_screen.dart';
import 'package:music_player/features/playback/mini_player.dart';

/// A way to look for songs that has no tab of its own.
class GroupsScreen extends ConsumerWidget {
  const new genres({super.key})
    : title = 'ジャンル',
      empty =
          '曲のタグにジャンルがありません。\n'
          'Android 10以前では、ジャンルを読み取れません。',
      _groups = _genres;

  const new folders({super.key})
    : title = 'フォルダー',
      empty = '曲がありません。',
      _groups = _folders;

  final String title;
  final String empty;
  final List<SongGroup> Function(Library) _groups;

  static List<SongGroup> _genres(Library library) => library.genres;
  static List<SongGroup> _folders(Library library) => library.folders;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: AsyncBody(
      value: ref.watch(libraryProvider),
      builder: (library) => GroupList(_groups(library), empty: empty),
    ),
    bottomNavigationBar: const MiniPlayer(),
  );
}

class GroupList extends StatelessWidget {
  const new(this.groups, {this.empty = '曲のタグに情報がありません。', super.key});

  final List<SongGroup> groups;
  final String empty;

  @override
  Widget build(BuildContext context) => groups.isEmpty
      ? Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(empty, textAlign: TextAlign.center),
          ),
        )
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
