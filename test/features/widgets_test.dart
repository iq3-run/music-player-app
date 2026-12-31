import 'dart:convert';

import 'package:app_kit/app_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_player/features/playback/playback_controller.dart';
import 'package:music_player/features/playlists/playlists_controller.dart';
import 'package:music_player/features/widgets/widget_updater.dart';
import 'package:music_widgets/music_widgets.dart';
import 'package:song_audio/song_audio.dart';

import '../fakes.dart';

class _FakeWidgets implements MusicWidgets {
  final List<WidgetPlayback?> playbacks = [];
  List<WidgetPlaylist> playlists = [];
  late WidgetCommands commands;

  @override
  Future<void> showPlayback(WidgetPlayback? playback) async =>
      playbacks.add(playback);

  @override
  Future<void> showPlaylists(List<WidgetPlaylist> playlists) async =>
      this.playlists = playlists;

  @override
  Future<void> listen(WidgetCommands commands) async =>
      this.commands = commands;
}

final List<Song> _songs = [
  song('朝', artist: '花子', duration: const Duration(seconds: 100)),
  song('昼'),
  song('夜'),
];

typedef _App = ({
  ProviderContainer container,
  _FakeWidgets widgets,
  FakePlayer player,
});

/// As after the process has ended: only the files are left.
Future<_App> _start({
  List<Song>? queue,
  Duration at = Duration.zero,
  bool settle = true,
}) async {
  final player = FakePlayer();
  final widgets = _FakeWidgets();
  final store = MemoryDocumentStore();
  store.documents['library.json'] = jsonEncode([
    for (final s in _songs) s.toJson(),
  ]);
  store.documents['playlists.json'] = jsonEncode({
    'playlists': [
      {
        'id': '1',
        'name': '通勤',
        'paths': ['/music/昼.mp3', '/music/消えた曲.mp3', '/music/朝.mp3'],
      },
      {'id': '2', 'name': '空', 'paths': <String>[]},
    ],
    'favorites': ['/music/夜.mp3'],
  });
  if (queue != null) {
    store.documents['queue.json'] = jsonEncode({
      'entries': [
        for (final (i, s) in queue.indexed) ['${i + 1}', s.path],
      ],
      'unshuffled': null,
      'repeat': 'off',
      'speed': 1,
      'semitones': 0,
    });
    store.documents['position.json'] = jsonEncode({
      'id': '1',
      'ms': at.inMilliseconds,
    });
  }
  final container = ProviderContainer.test(
    retry: (_, _) => null,
    overrides: [
      ...testOverrides(
        device: FakeDevice(_songs),
        player: player,
        store: store,
      ),
      musicWidgetsProvider.overrideWithValue(widgets),
    ],
  );
  WidgetUpdater(container).start();
  if (settle) await pumpEventQueue();
  return (container: container, widgets: widgets, player: player);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('起動すると、前回の曲を途中の位置で表示する', () async {
    final app = await _start(queue: _songs, at: const Duration(seconds: 25));
    expect(app.widgets.playbacks, isNot(contains(null)), reason: '一瞬でも消さない');
    final shown = app.widgets.playbacks.last!;
    expect(shown.title, '朝');
    expect(shown.artist, '花子');
    expect(shown.playing, isFalse);
    expect(shown.progress, 0.25);
  });

  test('曲を選んでいなければ、そう伝える', () async {
    final app = await _start();
    expect(app.widgets.playbacks, [null]);
    await app.widgets.commands.toggle();
    expect(app.player.isPlaying, isFalse);
  });

  test('ボタンで、再生、一時停止、曲の移動ができる', () async {
    final app = await _start(queue: _songs);
    await app.widgets.commands.toggle();
    await pumpEventQueue();
    expect(app.player.isPlaying, isTrue);
    expect(app.widgets.playbacks.last!.playing, isTrue);

    await app.widgets.commands.next();
    await pumpEventQueue();
    expect(app.widgets.playbacks.last!.title, '昼');
    await app.widgets.commands.previous();
    await pumpEventQueue();
    expect(app.widgets.playbacks.last!.title, '朝');

    await app.widgets.commands.toggle();
    await pumpEventQueue();
    expect(app.widgets.playbacks.last!.playing, isFalse);
  });

  test('進み具合は、5秒おきにだけ伝える', () async {
    final app = await _start(queue: _songs);
    await app.widgets.commands.toggle();
    await pumpEventQueue();
    final before = app.widgets.playbacks.length;
    for (var i = 0; i < 20; i++) {
      app.player.advance(const Duration(milliseconds: 500));
      await pumpEventQueue();
    }
    expect(app.widgets.playbacks.length - before, 2);
    expect(app.widgets.playbacks.last!.progress, 0.1);
  });

  test('プレイリストは、再生できる曲があるものだけを出す', () async {
    final app = await _start();
    expect(
      [for (final p in app.widgets.playlists) (p.name, p.songCount)],
      [('お気に入り', 1), ('通勤', 2)],
    );
    await app.container.read(playlistsProvider.notifier).rename('1', '朝の電車');
    await pumpEventQueue();
    expect(app.widgets.playlists.last.name, '朝の電車');
  });

  test('プレイリストを押すと、その曲を順に再生する', () async {
    final app = await _start(queue: _songs);
    await app.widgets.commands.playPlaylist('1');
    expect(app.player.titles, ['昼', '朝']);
    expect(app.player.isPlaying, isTrue);

    await app.widgets.commands.playPlaylist('favorites');
    expect(app.player.titles, ['夜']);

    await app.widgets.commands.playPlaylist('消したもの');
    expect(app.player.titles, ['夜'], reason: '今の再生を止めない');
  });

  test('起動の途中で押しても、復元してから再生する', () async {
    final app = await _start(queue: _songs, settle: false);
    expect(app.container.read(playbackProvider).song, isNull);
    await app.widgets.commands.toggle();
    expect(app.player.isPlaying, isTrue);
    expect(app.player.title, '朝');
  });
}
