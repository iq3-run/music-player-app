import 'package:app_kit/app_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_player/core/format.dart';
import 'package:music_player/features/library/song_tile.dart';
import 'package:music_player/features/lyrics/lyrics_view.dart';
import 'package:music_player/features/playback/gesture_artwork.dart';
import 'package:music_player/features/playback/playback_controller.dart';
import 'package:music_player/features/playback/queue_screen.dart';
import 'package:music_player/features/playback/sleep_sheet.dart';
import 'package:music_player/features/playlists/playlists_controller.dart';
import 'package:music_player/features/sound/equalizer_sheet.dart';
import 'package:music_player/features/sound/profiles.dart';
import 'package:music_player/features/sound/sound.dart';
import 'package:music_player/features/sound/sound_sheet.dart';
import 'package:song_audio/song_audio.dart';

class NowPlayingScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends ConsumerState<NowPlayingScreen> {
  /// In place of the cover.
  bool _lyrics = false;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(playbackProvider);
    final song = state.song;
    if (song == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('再生リストは空です。')),
      );
    }
    final cover = _lyrics
        ? LyricsView(song)
        : Padding(
            padding: const EdgeInsets.all(16),
            child: GestureArtwork(song),
          );
    final controls = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _Title(song, failedTitle: state.failedTitle),
        const _SeekBar(),
        _Buttons(state),
        _Extras(state),
      ],
    );
    return Scaffold(
      appBar: AppBar(
        leading: const CloseButton(),
        actions: [
          IconButton(
            tooltip: _lyrics ? 'ジャケットを表示' : '歌詞を表示',
            isSelected: _lyrics,
            icon: const Icon(Icons.lyrics_outlined),
            selectedIcon: const Icon(Icons.lyrics),
            onPressed: () => setState(() => _lyrics = !_lyrics),
          ),
          IconButton(
            tooltip: '曲のメニュー',
            icon: const Icon(Icons.more_vert),
            onPressed: () => showSongMenu(context, song),
          ),
        ],
      ),
      body: SafeArea(
        child: OrientationBuilder(
          builder: (context, orientation) => Flex(
            direction: orientation == Orientation.portrait
                ? Axis.vertical
                : Axis.horizontal,
            children: [
              Expanded(child: cover),
              if (orientation == Orientation.portrait)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: controls,
                )
              else
                Expanded(
                  child: Center(child: SingleChildScrollView(child: controls)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Title extends ConsumerWidget {
  const new(this.song, {this.failedTitle});

  final Song song;
  final String? failedTitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final favorite =
        ref.watch(playlistsProvider).value?.favorites.contains(song.path) ??
        false;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 12, 0),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  song.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: text.titleLarge,
                ),
                Text(
                  [song.artist ?? 'アーティスト不明', ?song.album].join('・'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodyMedium,
                ),
                if (failedTitle != null)
                  Text(
                    '「$failedTitle」を再生できませんでした',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: favorite ? 'お気に入りから外す' : 'お気に入りに追加',
            isSelected: favorite,
            icon: const Icon(Icons.favorite_border),
            selectedIcon: const Icon(Icons.favorite),
            onPressed: () => saveWithFeedback(
              ScaffoldMessenger.of(context),
              () => ref
                  .read(playlistsProvider.notifier)
                  .toggleFavorite(song.path),
            ),
          ),
        ],
      ),
    );
  }
}

class _SeekBar extends ConsumerStatefulWidget {
  const new();

  @override
  ConsumerState<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends ConsumerState<_SeekBar> {
  /// While the user drags.
  double? _dragged;

  @override
  Widget build(BuildContext context) {
    final total = ref.watch(playbackProvider.select((s) => s.song?.duration));
    final max = (total ?? Duration.zero).inMilliseconds.toDouble();
    final position = ref.watch(positionProvider).value ?? Duration.zero;
    final value = _dragged ?? position.inMilliseconds.toDouble().clamp(0, max);
    final shown = Duration(milliseconds: value.round());
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        children: [
          Slider(
            value: value.clamp(0, max),
            max: max,
            semanticFormatterCallback: (v) =>
                formatClock(Duration(milliseconds: v.round())),
            onChanged: max == 0 ? null : (v) => setState(() => _dragged = v),
            onChangeEnd: (v) async {
              await ref
                  .read(playbackProvider.notifier)
                  .seek(Duration(milliseconds: v.round()));
              if (mounted) setState(() => _dragged = null);
            },
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(formatClock(shown)),
                Text(formatClock(total ?? Duration.zero)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Buttons extends ConsumerWidget {
  const new(this.state);

  final PlaybackState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = ref.read(playbackProvider.notifier);
    final (repeatIcon, repeatText, nextRepeat) = switch (state.repeat) {
      PlayerRepeat.off => (Icons.repeat, 'リピートなし', PlayerRepeat.all),
      PlayerRepeat.all => (Icons.repeat, '全曲リピート中', PlayerRepeat.one),
      PlayerRepeat.one => (Icons.repeat_one, '1曲リピート中', PlayerRepeat.off),
    };
    final shuffled = state.queue.isShuffled;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          IconButton(
            tooltip: shuffled ? 'シャッフル中' : 'シャッフルなし',
            isSelected: shuffled,
            style: shuffled ? _selected(context) : null,
            icon: const Icon(Icons.shuffle),
            onPressed: () => playback.setShuffle(on: !shuffled),
          ),
          IconButton(
            tooltip: '前の曲',
            iconSize: 40,
            icon: const Icon(Icons.skip_previous),
            onPressed: playback.previous,
          ),
          IconButton.filled(
            tooltip: state.playing ? '一時停止' : '再生',
            iconSize: 48,
            icon: Icon(state.playing ? Icons.pause : Icons.play_arrow),
            onPressed: playback.toggle,
          ),
          IconButton(
            tooltip: '次の曲',
            iconSize: 40,
            icon: const Icon(Icons.skip_next),
            onPressed: state.hasNext ? playback.next : null,
          ),
          IconButton(
            tooltip: repeatText,
            isSelected: state.repeat != PlayerRepeat.off,
            style: state.repeat == PlayerRepeat.off ? null : _selected(context),
            icon: Icon(repeatIcon),
            onPressed: () => playback.setRepeat(nextRepeat),
          ),
        ],
      ),
    );
  }

  static ButtonStyle _selected(BuildContext context) => IconButton.styleFrom(
    backgroundColor: Theme.of(context).colorScheme.secondaryContainer,
  );
}

class _Extras extends StatelessWidget {
  const new(this.state);

  final PlaybackState state;

  @override
  Widget build(BuildContext context) {
    final sound = state.sound;
    final own = state.soundTarget is! GeneralTarget;
    final ownEqualizer = state.equalizerTarget is! GeneralTarget;
    final sleeping = state.sleepAt != null || state.sleepAfterSong;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
      child: Wrap(
        alignment: WrapAlignment.center,
        children: [
          TextButton.icon(
            onPressed: () => showFormSheet(context, const SoundSheet()),
            icon: const Icon(Icons.tune),
            label: Text(
              own || sound != const Sound()
                  ? '${formatSpeed(sound.speed)} '
                        '${formatSigned(sound.semitones)}'
                        '${own ? '（${state.soundTarget.label}）' : ''}'
                  : '速度・ピッチ',
            ),
          ),
          TextButton.icon(
            onPressed: () => showFormSheet(context, const EqualizerSheet()),
            icon: const Icon(Icons.equalizer),
            label: Text(
              'イコライザー'
              '${state.equalizer.on ? '：オン' : ''}'
              '${ownEqualizer ? '（${state.equalizerTarget.label}）' : ''}',
            ),
          ),
          TextButton.icon(
            onPressed: () => showFormSheet(context, const SleepSheet()),
            icon: Icon(sleeping ? Icons.bedtime : Icons.bedtime_outlined),
            label: Text(sleeping ? 'タイマー中' : 'タイマー'),
          ),
          TextButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const QueueScreen()),
            ),
            icon: const Icon(Icons.queue_music),
            label: const Text('再生リスト'),
          ),
        ],
      ),
    );
  }
}
