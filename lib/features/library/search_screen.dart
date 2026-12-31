import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_player/features/library/library_controller.dart';
import 'package:music_player/features/library/song_list_screen.dart';
import 'package:music_player/features/playback/mini_player.dart';

class SearchScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final found = ref.watch(libraryProvider).value?.search(_query) ?? const [];
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
            hintText: '曲名、アーティスト、アルバム',
            border: InputBorder.none,
          ),
          onChanged: (text) => setState(() => _query = text),
        ),
      ),
      body: found.isEmpty
          ? Center(child: Text(_query.trim().isEmpty ? '' : '見つかりませんでした。'))
          : SongList(songs: found),
      bottomNavigationBar: const MiniPlayer(),
    );
  }
}
