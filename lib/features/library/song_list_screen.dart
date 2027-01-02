import 'package:app_kit/app_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_player/core/format.dart';
import 'package:music_player/features/library/artwork.dart';
import 'package:music_player/features/library/library.dart';
import 'package:music_player/features/library/song_tile.dart';
import 'package:music_player/features/playback/mini_player.dart';
import 'package:music_player/features/playback/playback_controller.dart';
import 'package:music_player/features/playlists/places.dart';
import 'package:music_player/features/sound/equalizer_sheet.dart';
import 'package:music_player/features/sound/profiles.dart';
import 'package:music_player/features/sound/sound_sheet.dart';
import 'package:song_audio/song_audio.dart';

/// A fixed list of songs, such as an album.
class SongListScreen extends StatelessWidget {
  const new({
    required this.title,
    required this.songs,
    this.subtitle,
    this.empty = '曲がありません。',
    this.actions = const [],
    super.key,
  });

  new group(SongGroup group, {super.key})
    : title = group.name,
      subtitle = group.subtitle,
      songs = group.songs,
      empty = '',
      actions = [if (group.isAlbum) _AlbumSound(group)];

  final String title;
  final String? subtitle;
  final List<Song> songs;
  final String empty;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title), actions: actions),
    body: songs.isEmpty
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(empty, textAlign: TextAlign.center),
            ),
          )
        : SongList(
            songs: songs,
            header: SongListHeader(songs: songs, subtitle: subtitle),
          ),
    bottomNavigationBar: const MiniPlayer(),
  );
}

class _AlbumSound extends StatelessWidget {
  const new(this.album);

  final SongGroup album;

  @override
  Widget build(BuildContext context) {
    final target = AlbumTarget([for (final s in album.songs) s.path]);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'アルバムの速度・ピッチ',
          icon: const Icon(Icons.tune),
          onPressed: () => showFormSheet(
            context,
            SoundSheet(only: target, name: album.name),
          ),
        ),
        IconButton(
          tooltip: 'アルバムのイコライザー',
          icon: const Icon(Icons.equalizer),
          onPressed: () => showFormSheet(
            context,
            EqualizerSheet(only: target, name: album.name),
          ),
        ),
      ],
    );
  }
}

class SongList extends ConsumerWidget {
  const new({required this.songs, this.header, super.key});

  final List<Song> songs;
  final Widget? header;

  @override
  Widget build(BuildContext context, WidgetRef ref) => CustomScrollView(
    slivers: [
      SliverToBoxAdapter(child: header),
      SliverList.builder(
        itemCount: songs.length,
        itemBuilder: (context, i) => SongTile(
          songs[i],
          onTap: () =>
              ref.read(playbackProvider.notifier).playSongs(songs, start: i),
        ),
      ),
      const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
    ],
  );
}

class SongListHeader extends StatelessWidget {
  const new({required this.songs, this.subtitle, this.playlist, super.key});

  final List<Song> songs;
  final String? subtitle;
  final String? playlist;

  @override
  Widget build(BuildContext context) {
    final total = songs.fold(Duration.zero, (sum, s) => sum + s.duration);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Row(
        spacing: 16,
        children: [
          Artwork(songs.first, size: 112, radius: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                if (subtitle != null)
                  Text(
                    subtitle!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                Text('${songs.length}曲・${formatClock(total)}'),
                PlayButtons(songs, playlist: playlist),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class PlayButtons extends ConsumerWidget {
  const new(this.songs, {this.playlist, super.key});

  final List<Song> songs;

  /// The ID of the playlist that the songs are from.
  final String? playlist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = ref.read(playbackProvider.notifier);
    final id = playlist;
    final point = id == null
        ? null
        : resumePoint(
            songs,
            ref.watch(placesProvider.select((p) => p.value?[id])),
          );
    void start() =>
        playback.playSongs(songs, shuffle: false, playlist: playlist);
    final buttons = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (point == null)
          FilledButton.icon(
            onPressed: start,
            icon: const Icon(Icons.play_arrow),
            label: const Text('再生'),
          )
        else ...[
          FilledButton.icon(
            onPressed: () =>
                playback.resumePlaylist(songs, id!, shuffle: false),
            icon: const Icon(Icons.play_arrow),
            label: const Text('続きから再生'),
          ),
          FilledButton.tonalIcon(
            onPressed: start,
            icon: const Icon(Icons.replay),
            label: const Text('最初から'),
          ),
        ],
        FilledButton.tonalIcon(
          onPressed: () =>
              playback.playSongs(songs, shuffle: true, playlist: playlist),
          icon: const Icon(Icons.shuffle),
          label: const Text('シャッフル'),
        ),
      ],
    );
    if (point == null) return buttons;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Text(
          '続き：${songs[point.start].title}（${formatClock(point.position)}）',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        buttons,
      ],
    );
  }
}
