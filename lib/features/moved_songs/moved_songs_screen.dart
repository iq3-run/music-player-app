import 'package:app_kit/app_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_player/features/library/artwork.dart';
import 'package:music_player/features/moved_songs/moved_songs_controller.dart';
import 'package:song_audio/song_audio.dart';

/// Leads to [MovedSongsScreen] when there is something to decide.
class MovedSongsBanner extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(unsureMovesProvider.select((m) => m.length));
    if (count == 0) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    return ListTile(
      tileColor: colors.secondaryContainer,
      textColor: colors.onSecondaryContainer,
      iconColor: colors.onSecondaryContainer,
      leading: const Icon(Icons.drive_file_move_outlined),
      title: Text('移動したかもしれない曲が$count曲あります'),
      subtitle: const Text('同じ曲を選ぶと、プレイリストなどに引き継ぎます。'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const MovedSongsScreen())),
    );
  }
}

class MovedSongsScreen extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unsure = ref.watch(unsureMovesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('移動した曲の確認')),
      body: unsure.isEmpty
          ? const Center(child: Text('確かめる曲はありません。'))
          : ContentList(
              children: [
                const Text(
                  '元の場所に見つからない曲です。同じ曲を選ぶと、'
                  'プレイリスト、お気に入り、再生の記録を引き継ぎます。'
                  'SDカードを外しているだけなら、そのままで構いません。',
                ),
                for (final u in unsure) _Question(u.missing, u.candidates),
              ],
            ),
    );
  }
}

class _Question extends ConsumerWidget {
  const new(this.missing, this.candidates);

  final Song missing;
  final List<Song> candidates;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messenger = ScaffoldMessenger.of(context);
    final controller = ref.read(missingSongsProvider.notifier);
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            title: Text(missing.title),
            subtitle: Text('元の場所：${_place(missing)}'),
          ),
          for (final song in candidates)
            ListTile(
              leading: Artwork(song, size: 48),
              title: Text(_place(song)),
              subtitle: const Text('この曲に引き継ぐ'),
              onTap: () => saveWithFeedback(messenger, () async {
                if (await controller.hasRecords(song)) {
                  if (!context.mounted || !await _confirmMerge(context)) return;
                }
                await controller.link(missing, song);
                messenger
                  ..clearSnackBars()
                  ..showSnackBar(
                    SnackBar(content: Text('「${missing.title}」を引き継ぎました')),
                  );
              }),
            ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              onPressed: () =>
                  saveWithFeedback(messenger, () => controller.forget(missing)),
              child: const Text('どれでもない'),
            ),
          ),
        ],
      ),
    );
  }

  Future<bool> _confirmMerge(BuildContext context) => confirm(
    context,
    title: '1曲にまとめますか？',
    message:
        '選んだ曲には、すでにプレイリストや再生の記録などがあります。'
        'まとめると、元の2曲に分けることはできません。',
    action: 'まとめる',
  );

  static String _place(Song song) =>
      song.path.replaceFirst(RegExp(r'^/storage/emulated/\d+/'), '');
}
