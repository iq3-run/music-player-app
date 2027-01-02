import 'dart:convert';

import 'package:app_kit/app_kit.dart';
import 'package:audio_service/audio_service.dart'
    show AndroidContentStyle, AudioService, MediaItem;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_player/features/car/car_browser.dart';
import 'package:music_player/features/library/library_controller.dart';
import 'package:music_player/features/playback/audio_handler.dart';
import 'package:music_player/features/playback/play_history.dart';
import 'package:music_player/features/playback/playback_controller.dart';
import 'package:music_player/features/playlists/playlist.dart';
import 'package:music_player/features/playlists/playlists_controller.dart';
import 'package:music_player/features/settings/settings_controller.dart';
import 'package:song_audio/song_audio.dart';

import '../fakes.dart';

final List<Song> _songs = [
  song('夜の道', artist: '青井', album: '春', albumId: 1, track: 2),
  song('朝', artist: '青井', album: '春', albumId: 1, track: 1),
  song('海', artist: '赤木', genre: 'Jazz'),
  song('春', artist: '赤木'),
];

/// Started by the car: no screen has read the music yet.
class _Car {
  new({List<Song>? songs, MemoryDocumentStore? store, bool allowed = true})
    : device = FakeDevice(songs ?? _songs),
      store = store ?? MemoryDocumentStore() {
    container = ProviderContainer.test(
      retry: (_, _) => null,
      overrides: testOverrides(
        device: device,
        player: player,
        store: this.store,
      ),
    );
    this.store.documents['settings.json'] = jsonEncode(
      Settings(androidAuto: allowed).toJson(),
    );
    handler = MusicAudioHandler(container);
  }

  final FakeDevice device;
  final MemoryDocumentStore store;
  final player = FakePlayer();
  late final ProviderContainer container;
  late final MusicAudioHandler handler;

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 50));

  Future<List<MediaItem>> open([List<String> path = const []]) async {
    var items = await handler.getChildren(AudioService.browsableRootId);
    await settle();
    for (final title in path) {
      items = await handler.getChildren(
        items.singleWhere((i) => i.title == title).id,
      );
    }
    return items;
  }

  Future<void> play(List<String> path) async {
    final items = await open(path.sublist(0, path.length - 1));
    final item = items.singleWhere((i) => i.title == path.last);
    expect(item.playable, isTrue);
    await handler.playFromMediaId(item.id);
  }

  PlaybackState get state => container.read(playbackProvider);
}

List<String> _titles(Iterable<MediaItem> items) => [
  for (final i in items) i.title,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('画面を開かなくても、曲を読み込んで一覧を出す', () async {
    final car = _Car();
    final tabs = await car.open();
    expect(_titles(tabs), ['プレイリスト', 'アルバム', 'アーティスト', '曲']);
    expect(tabs.any((t) => t.playable!), isFalse);
    expect(_titles(await car.open(['アーティスト'])), ['赤木', '青井']);
    expect(_titles(await car.open(['アルバム', '春'])), ['シャッフル再生', '朝', '夜の道']);
    final album = (await car.open(['アルバム'])).single;
    expect(album.displaySubtitle, '青井');
    expect(
      '${album.artUri}',
      'content://com.iq3run.song_audio.artwork/album-1',
    );
  });

  test('選んだ曲から、その一覧を続けて再生する', () async {
    final car = _Car();
    await car.play(['アルバム', '春', '夜の道']);
    expect(car.player.titles, ['朝', '夜の道']);
    expect(car.player.title, '夜の道');
    expect(car.state.playing, isTrue);
    await car.play(['曲', 'シャッフル再生']);
    expect(car.state.queue.isShuffled, isTrue);
    expect(car.player.titles.toSet(), {for (final s in _songs) s.title});
  });

  test('プレイリストから再生すると、その設定が効くようにする', () async {
    final car = _Car();
    final playlists = car.container.read(playlistsProvider.notifier);
    await playlists.put(
      Playlist(
        id: 'drive',
        name: '運転',
        paths: [_songs[2].path, '/gone.mp3', _songs[0].path],
      ),
    );
    await playlists.put(
      const Playlist(id: 'gone', name: '空', paths: ['/gone.mp3']),
    );
    await playlists.toggleFavorite(_songs[3].path);
    await car.container.read(playHistoryProvider.notifier).add(_songs[1].path);
    expect(_titles(await car.open(['プレイリスト'])), [
      'お気に入り',
      'よく聴く曲',
      '最近聴いた曲',
      '最近追加した曲',
      '運転',
    ]);
    await car.play(['プレイリスト', '運転', '海']);
    expect(car.player.titles, ['海', '夜の道']);
    expect(car.state.queue.current!.playlist, 'drive');
  });

  test('シャッフルの後でも、選んだ曲からは一覧の順に再生する', () async {
    final car = _Car();
    await car.play(['曲', 'シャッフル再生']);
    await car.play(['アルバム', '春', '朝']);
    expect(car.state.queue.isShuffled, isFalse);
    expect(car.player.titles, ['朝', '夜の道']);
    expect(car.player.title, '朝');
  });

  test('プレイリストを続きから再生できる', () async {
    final car = _Car();
    final playlists = car.container.read(playlistsProvider.notifier);
    await playlists.put(
      Playlist(
        id: 'drive',
        name: '運転',
        paths: [for (final s in _songs) s.path],
      ),
    );
    const drive = ['プレイリスト', '運転'];
    expect(_titles(await car.open(drive)), isNot(contains('続きから再生')));
    await car.play([...drive, _songs[2].title]);
    car.player.advance(const Duration(minutes: 1));
    for (final resume in [
      () => car.play([...drive, '続きから再生']),
      () => car.handler.playFromSearch('運転'),
    ]) {
      await car.play(['アルバム', '春', '朝']);
      await resume();
      expect(car.player.title, _songs[2].title);
      expect(car.player.position, const Duration(minutes: 1));
    }
  });

  test('長い一覧は分けて見せ、再生は全体を続ける', () async {
    final car = _Car(
      songs: [
        for (var i = 0; i < longestCarList * 2 + 1; i++)
          song('曲${'$i'.padLeft(3, '0')}'),
      ],
    );
    final parts = await car.open(['曲']);
    expect(_titles(parts), [
      'シャッフル再生',
      '曲000 〜 曲199',
      '曲200 〜 曲399',
      '曲400 〜 曲400',
    ]);
    await car.play(['曲', '曲200 〜 曲399', '曲201']);
    expect(car.player.title, '曲201');
    expect(car.player.titles, hasLength(401));

    final page = await car.handler.getChildren(parts[1].id, const {
      'android.media.browse.extra.PAGE': 1,
      'android.media.browse.extra.PAGE_SIZE': 2,
    });
    expect(_titles(page), ['曲002', '曲003']);
  });

  test('分けたアルバムの一覧は、ジャケットがないので行で見せる', () async {
    final car = _Car(
      songs: [
        for (var i = 0; i <= longestCarList; i++)
          song('曲$i', album: '盤$i', albumId: i),
      ],
    );
    final parts = await car.open(['アルバム']);
    expect(parts, hasLength(2));
    for (final part in parts) {
      expect(
        part.extras?[singleItemHintKey],
        AndroidContentStyle.listItemHintValue,
      );
    }
  });

  test('開いている一覧の中身が変わったら知らせる', () async {
    final car = _Car();
    final tabs = await car.open();
    var changes = 0;
    car.handler.subscribeToChildren(tabs[3].id).listen((_) => changes++);
    var rootChanges = 0;
    car.handler
        .subscribeToChildren(AudioService.browsableRootId)
        .listen((_) => rootChanges++);
    await car.settle();
    expect(changes, 0);
    car.device.songs = [..._songs, song('新しい曲')];
    await car.container.read(libraryProvider.notifier).refresh();
    await car.settle();
    expect(changes, greaterThan(0));
    expect(rootChanges, 0);
    expect(_titles(await car.open(['曲'])), contains('新しい曲'));
  });

  test('一覧をいくつ開いても、変化は一覧ごとに1度だけ知らせる', () async {
    final car = _Car();
    final albums = (await car.open())[1].id;
    final playlists = (await car.open())[0].id;
    for (var i = 0; i < 20; i++) {
      car.handler.subscribeToChildren(jsonEncode(['album', i]));
      expect(
        car.handler.subscribeToChildren(albums),
        same(car.handler.subscribeToChildren(albums)),
      );
    }
    await car.container.read(playHistoryProvider.future);
    await car.container.read(playlistsProvider.future);
    await car.settle();
    final changes = {albums: 0, playlists: 0};
    for (final id in changes.keys) {
      car.handler
          .subscribeToChildren(id)
          .listen((_) => changes[id] = changes[id]! + 1);
    }
    await car.settle();
    changes.updateAll((_, _) => 0);
    await car.container.read(playHistoryProvider.notifier).add(_songs[0].path);
    await car.settle();
    expect(changes, {albums: 0, playlists: 1});
    car.device.songs = [..._songs, song('新しい曲')];
    await car.container.read(libraryProvider.notifier).refresh();
    await car.settle();
    expect(changes, {albums: 1, playlists: 2});
  });

  group('声で', () {
    Future<_Car> start() async {
      final car = _Car();
      await car.open();
      return car;
    }

    test('アーティスト、ジャンル、お気に入りを再生する', () async {
      final car = await start();
      await car.handler.playFromSearch('青井');
      expect(car.player.titles, ['朝', '夜の道']);
      await car.handler.playFromSearch('ｊａｚｚ');
      expect(car.player.titles, ['海']);
      await car.container
          .read(playlistsProvider.notifier)
          .toggleFavorite(_songs[3].path);
      await car.handler.playFromSearch('お気に入り');
      expect(car.player.titles, ['春']);
    });

    test('シャッフルの後でも、頼んだものは順に再生する', () async {
      final car = await start();
      await car.play(['曲', 'シャッフル再生']);
      await car.handler.playFromSearch('青井');
      expect(car.state.queue.isShuffled, isFalse);
      expect(car.player.titles, ['朝', '夜の道']);
    });

    test('同じ名前の曲を、アルバムより先に選ぶ', () async {
      final car = await start();
      await car.handler.playFromSearch('春');
      expect(car.player.title, '春');
    });

    test('端末が読み取った曲名とアーティストで絞り込む', () async {
      final car = await start();
      await car.handler.playFromSearch('青井の朝をかけて', const {
        'android.intent.extra.title': '朝',
        'android.intent.extra.artist': '青井',
      });
      expect(car.player.titles, ['朝']);
    });

    test('曲を言わないときは続きから、なければシャッフルで再生する', () async {
      final car = await start();
      await car.handler.playFromSearch('');
      expect(car.state.queue.isShuffled, isTrue);
      expect(car.state.playing, isTrue);
      final title = car.player.title;
      await car.handler.pause();
      await car.handler.playFromSearch('');
      expect(car.state.playing, isTrue);
      expect(car.player.title, title);
    });

    test('見つからないときは、再生を変えずに伝える', () async {
      final car = await start();
      await car.handler.playFromSearch('海');
      await car.handler.playFromSearch('存在しない曲');
      final shown = car.handler.playbackState.value;
      expect(shown.errorMessage, '「存在しない曲」は見つかりませんでした');
      expect(shown.playing, isTrue);
      expect(car.player.title, '海');
      await car.handler.pause();
      expect(car.handler.playbackState.value.errorMessage, isNull);
    });
  });

  test('文字で探すと、アーティスト、アルバム、曲の順に出す', () async {
    final car = _Car();
    await car.open();
    final found = await car.handler.search('青');
    expect(_titles(found), ['青井', '夜の道', '朝']);
    await car.handler.playFromMediaId(found.last.id);
    expect(car.player.title, '朝');
  });

  test('知らないIDや読めないデータでも、エラーを返さない', () async {
    // audio_service would crash the app if there were one.
    final car = _Car(
      store: MemoryDocumentStore()..documents['playlists.json'] = '{',
    );
    final tabs = await car.open();
    expect(await car.handler.getChildren(tabs.first.id), isEmpty);
    for (final id in [
      'recent',
      '[]',
      '3',
      jsonEncode(['album', 99]),
      jsonEncode(['playlist', 'x']),
    ]) {
      expect(await car.handler.getChildren(id), isEmpty, reason: id);
      await car.handler.playFromMediaId(id);
    }
    await car.handler.playFromMediaId(jsonEncode(['songs', null, 'play', '/']));
    expect(car.state.song, isNull);
  });

  test('設定がオフの間は何も渡さず、オンにするとすぐ使える', () async {
    final car = _Car(allowed: false);
    final songs = jsonEncode(['songs', null]);
    final song = jsonEncode(['songs', null, 'play', _songs[0].path]);
    final root = await car.open();
    expect(_titles(root), ['スマートフォンの音楽帖の設定で、Android Autoをオンにしてください']);
    for (final id in [root.single.id, songs]) {
      expect(await car.handler.getChildren(id), isEmpty);
    }
    expect(await car.handler.search('青井'), isEmpty);
    await car.handler.playFromMediaId(song);
    await car.handler.playFromSearch('青井');
    expect(car.state.song, isNull);
    expect(car.device.artworkShared, isFalse);

    var changes = 0;
    car.handler
        .subscribeToChildren(AudioService.browsableRootId)
        .listen((_) => changes++);
    final settings = car.container.read(settingsProvider.notifier);
    await settings.edit((s) => s.copyWith(androidAuto: true));
    await car.settle();
    expect(changes, 1);
    expect(car.device.artworkShared, isTrue);
    expect(await car.open(), hasLength(4));
    await car.handler.playFromMediaId(song);
    expect(car.player.title, _songs[0].title);

    await settings.edit((s) => s.copyWith(androidAuto: false));
    await car.settle();
    expect(car.device.artworkShared, isFalse);
    expect(await car.handler.getChildren(songs), isEmpty);
    expect(car.state.playing, isTrue, reason: '再生中の曲は止めない');
  });

  test('以前の版の設定は、オフとして読む', () {
    final json = const Settings(androidAuto: true).toJson();
    expect(Settings.fromJson(json).androidAuto, isTrue);
    json.remove('androidAuto');
    expect(Settings.fromJson(json).androidAuto, isFalse);
  });

  test('曲を読む許可がないときは、空の一覧を出す', () async {
    final car = _Car()..device.allowed = false;
    expect(await car.open(['曲']), isEmpty);
  });
}
