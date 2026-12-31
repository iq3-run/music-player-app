import 'package:app_kit/app_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_player/features/discover/similar_songs.dart';
import 'package:music_player/features/library/song_list_screen.dart';
import 'package:music_player/features/playlists/playlists_controller.dart';
import 'package:song_audio/song_audio.dart';

class SimilarScreen extends ConsumerStatefulWidget {
  const new({required this.title, required this.seeds, super.key});

  final String title;
  final List<Song> seeds;

  @override
  ConsumerState<SimilarScreen> createState() => _SimilarScreenState();
}

class _SimilarScreenState extends ConsumerState<SimilarScreen> {
  // Kept, or listening to the results would reorder them.
  late final List<Song> _found = ref.read(similarSongsFinderProvider)(
    widget.seeds,
  );

  @override
  Widget build(BuildContext context) => SongListScreen(
    title: widget.title,
    subtitle: 'おすすめ順',
    songs: _found,
    empty:
        '似た曲が見つかりませんでした。\n'
        'アーティストやジャンルの情報と、一緒に聴いた曲やプレイリストを手がかりに探します。',
    actions: [
      if (_found.isNotEmpty)
        IconButton(
          tooltip: 'プレイリストとして保存',
          icon: const Icon(Icons.playlist_add_check),
          onPressed: () => saveWithFeedback(
            ScaffoldMessenger.of(context),
            () => ref.read(playlistsProvider.notifier).create(widget.title, [
              for (final s in _found) s.path,
            ]),
            message: 'プレイリスト「${widget.title}」を作りました',
          ),
        ),
    ],
  );
}
