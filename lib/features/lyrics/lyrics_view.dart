import 'dart:async';

import 'package:app_kit/app_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_player/features/library/library_controller.dart';
import 'package:music_player/features/lyrics/lyrics_controller.dart';
import 'package:music_player/features/playback/playback_controller.dart';
import 'package:song_audio/song_audio.dart';

/// The lyrics of the song that is playing.
class LyricsView extends ConsumerWidget {
  const new(this.song, {super.key});

  final Song song;

  @override
  Widget build(BuildContext context, WidgetRef ref) => switch (ref.watch(
    lyricsProvider(song.path),
  )) {
    AsyncValue(hasValue: true, :final value) =>
      value == null
          ? _Missing(song)
          : value.isTimed
          ? _TimedLyrics(value, key: ValueKey(song.path))
          : _PlainLyrics(value, key: ValueKey(song.path)),
    AsyncValue(hasError: true) => const Center(child: Text('歌詞を読み込めませんでした。')),
    _ => const Center(child: CircularProgressIndicator()),
  };
}

const _padding = EdgeInsets.symmetric(horizontal: 24, vertical: 16);

class _PlainLyrics extends StatelessWidget {
  const new(this.lyrics, {super.key});

  final Lyrics lyrics;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: _padding,
    child: SizedBox(
      width: double.infinity,
      child: Text(
        [for (final line in lyrics.lines) line.text].join('\n'),
        style: Theme.of(context).textTheme.titleMedium?.copyWith(height: 1.8),
      ),
    ),
  );
}

/// How long the lyrics stay where the user scrolled them.
const _browsingTime = Duration(seconds: 4);

class _TimedLyrics extends ConsumerStatefulWidget {
  const new(this.lyrics, {super.key});

  final Lyrics lyrics;

  @override
  ConsumerState<_TimedLyrics> createState() => _TimedLyricsState();
}

class _TimedLyricsState extends ConsumerState<_TimedLyrics> {
  late List<GlobalKey> _keys = _newKeys();
  Timer? _browsing;

  List<GlobalKey> _newKeys() => [
    for (final _ in widget.lyrics.lines) GlobalKey(),
  ];

  // The player's own position: the stream only reports changes, and nothing
  // while paused.
  int get _current =>
      widget.lyrics.indexAt(ref.read(songPlayerProvider).position);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _follow(jump: true));
  }

  @override
  void didUpdateWidget(_TimedLyrics old) {
    super.didUpdateWidget(old);
    if (old.lyrics != widget.lyrics) _keys = _newKeys();
  }

  @override
  void dispose() {
    _browsing?.cancel();
    super.dispose();
  }

  void _follow({bool jump = false}) {
    if (!mounted || _browsing != null) return;
    final line = _current < 0 ? null : _keys[_current].currentContext;
    if (line == null) return;
    Scrollable.ensureVisible(
      line,
      alignment: 0.4,
      duration: jump ? Duration.zero : const Duration(milliseconds: 300),
      curve: Curves.easeOut,
    );
  }

  bool _onScroll(UserScrollNotification scroll) {
    _browsing?.cancel();
    _browsing = Timer(_browsingTime, () {
      _browsing = null;
      _follow();
    });
    return false;
  }

  Future<void> _playFrom(Duration time) async {
    _browsing?.cancel();
    _browsing = null;
    final playback = ref.read(playbackProvider.notifier);
    await playback.seek(time);
    await playback.play();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(positionProvider.select((_) => _current), (_, _) => _follow());
    final current = ref.watch(positionProvider.select((_) => _current));
    final colors = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.titleLarge
        ?.copyWith(fontWeight: FontWeight.w600);
    return NotificationListener<UserScrollNotification>(
      onNotification: _onScroll,
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, line) in widget.lyrics.lines.indexed)
              Semantics(
                key: _keys[i],
                selected: i == current,
                child: InkWell(
                  onTap: () => _playFrom(line.time!),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 10,
                    ),
                    child: Text(
                      line.text.isEmpty ? '♪' : line.text,
                      style: style?.copyWith(
                        color: i == current
                            ? colors.primary
                            : colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Missing extends ConsumerWidget {
  const new(this.song);

  final Song song;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Center(
    child: SingleChildScrollView(
      padding: _padding,
      child: Column(
        spacing: 16,
        children: [
          Text('歌詞がありません', style: Theme.of(context).textTheme.titleMedium),
          const Text(
            '曲と同じ場所に、同じ名前の歌詞ファイル（.lrc）を置くと表示できます。'
            '置いてあるのに表示されないときは、そのフォルダーを選んでください。'
            '中にあるフォルダーもまとめて読めるようになります。',
          ),
          OutlinedButton.icon(
            onPressed: () =>
                saveWithFeedback(ScaffoldMessenger.of(context), () async {
                  final device = ref.read(deviceMusicProvider);
                  if (await device.chooseLyricsFolder()) {
                    ref.invalidate(lyricsProvider);
                  }
                }, failure: 'フォルダーを選べませんでした'),
            icon: const Icon(Icons.folder_open),
            label: const Text('フォルダーを選ぶ'),
          ),
        ],
      ),
    ),
  );
}
