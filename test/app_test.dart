import 'dart:convert';

import 'package:app_kit/app_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_player/app.dart';
import 'package:music_player/features/lyrics/lyrics_view.dart';
import 'package:music_player/features/playback/gesture_artwork.dart';
import 'package:song_audio/song_audio.dart';

import 'fakes.dart';

final List<Song> _library = [
  song('朝', artist: '花', album: '一日', albumId: 1, track: 1),
  song('昼', artist: '花', album: '一日', albumId: 1, track: 2),
  song('夜', artist: '月'),
];

typedef _App = ({
  FakeDevice device,
  FakePlayer player,
  FakeFiles files,
  MemoryDocumentStore store,
});

Future<_App> _open(
  WidgetTester tester, {
  FakeDevice? device,
  Map<String, String> documents = const {},
}) async {
  tester.view
    ..physicalSize = const Size(390, 844)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final app = (
    device: device ?? FakeDevice(_library),
    player: FakePlayer(),
    files: FakeFiles(),
    store: MemoryDocumentStore()..documents.addAll(documents),
  );
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: testOverrides(
        device: app.device,
        player: app.player,
        store: app.store,
        files: app.files,
      ),
      child: const MusicPlayerApp(),
    ),
  );
  await tester.pumpAndSettle();
  return app;
}

extension on WidgetTester {
  Future<void> tapAndWait(Finder finder) async {
    await tap(finder);
    await pumpAndSettle();
  }

  Future<void> openPlayer() async {
    await tapAndWait(find.text('朝'));
    await tapAndWait(find.text('朝').last);
  }
}

void main() {
  testWidgets('許可すると曲が並ぶ。断ったら設定の場所を案内する', (tester) async {
    final device = FakeDevice(_library)
      ..allowed = false
      ..allowsWhenAsked = false;
    await _open(tester, device: device);
    await tester.tapAndWait(find.text('曲を読み込む'));
    expect(find.textContaining('端末の設定の「アプリ」'), findsOneWidget);
    device.allowsWhenAsked = true;
    await tester.tapAndWait(find.text('曲を読み込む'));
    expect(find.text('朝'), findsOneWidget);
    expect(find.text('3曲'), findsOneWidget);
  });

  testWidgets('曲を選ぶと再生し、下の操作欄で止められる', (tester) async {
    final app = await _open(tester);
    await tester.tapAndWait(find.text('昼'));
    expect(app.player.title, '昼');
    expect(app.player.isPlaying, isTrue);
    await tester.tapAndWait(find.byTooltip('一時停止'));
    expect(app.player.isPlaying, isFalse);
  });

  testWidgets('ジャケットの操作で、時間と音量を変えられる', (tester) async {
    final app = await _open(tester);
    await tester.openPlayer();
    app.player.advance(const Duration(minutes: 1));
    final cover = tester.getRect(find.byType(GestureArtwork));

    Future<void> doubleTap(Offset at) async {
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(at);
      await tester.pump();
    }

    await doubleTap(cover.center + const Offset(80, 0));
    expect(app.player.position, const Duration(seconds: 70));
    expect(find.text('10秒進む'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await doubleTap(cover.center - const Offset(80, 0));
    expect(app.player.position, const Duration(seconds: 60));

    await tester.dragFrom(cover.center, const Offset(120, 0));
    await tester.pump();
    expect(app.player.position, greaterThan(const Duration(seconds: 75)));
    await tester.dragFrom(cover.center, const Offset(0, -100));
    await tester.pump();
    expect(app.device.currentVolume, greaterThan(0.6));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(find.textContaining('音量'), findsNothing);
  });

  testWidgets('再生リストを長押しで並べ替え、横に払って外せる', (tester) async {
    final app = await _open(tester);
    await tester.openPlayer();
    await tester.tapAndWait(find.text('再生リスト'));
    final before = [...app.player.titles];

    final drag = await tester.startGesture(
      tester.getCenter(find.text(before.first)),
    );
    await tester.pump(const Duration(milliseconds: 600));
    for (var i = 0; i < 8; i++) {
      await drag.moveBy(const Offset(0, 20));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await drag.up();
    await tester.pumpAndSettle();
    expect(app.player.titles, [before[1], before[2], before[0]]);

    await tester.drag(find.text(before[1]), const Offset(-500, 0));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    expect(app.player.titles, [before[2], before[0]]);
    expect(app.player.title, before[2]);
    // The time in which the player's reports are ignored.
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('ジャンルとフォルダーから曲を探して再生できる', (tester) async {
    final app = await _open(
      tester,
      device: FakeDevice([
        song('朝', genre: 'Jazz', folder: '/storage/emulated/0/Music/早起き'),
        song('昼', folder: '/storage/emulated/0/Music/早起き'),
        song('夜', genre: 'Rock', folder: '/storage/emulated/0/Music'),
      ]),
    );
    await tester.tapAndWait(find.text('ジャンル'));
    await tester.tapAndWait(find.text('Jazz'));
    await tester.tapAndWait(find.text('朝'));
    expect(app.player.titles, ['朝']);

    await tester.tapAndWait(find.byType(BackButton));
    await tester.tapAndWait(find.byType(BackButton));
    await tester.tapAndWait(find.text('フォルダー'));
    expect(find.text('Music・2曲'), findsOneWidget);
    await tester.tapAndWait(find.text('早起き'));
    await tester.tapAndWait(find.text('昼'));
    expect(app.player.titles, unorderedEquals(['朝', '昼']));
  });

  testWidgets('ジャンルのタグがなければ、そう伝える', (tester) async {
    await _open(tester);
    await tester.tapAndWait(find.text('ジャンル'));
    expect(find.textContaining('ジャンルがありません'), findsOneWidget);
  });

  testWidgets('曲をプレイリストに入れて、書き出せる', (tester) async {
    final app = await _open(tester);
    await tester.tapAndWait(find.byTooltip('「夜」のメニュー'));
    await tester.tapAndWait(find.text('プレイリストに追加'));
    await tester.tapAndWait(find.text('新しいプレイリスト'));
    await tester.enterText(find.byType(TextField), '寝る前');
    await tester.pump();
    await tester.tapAndWait(find.text('決定'));
    await tester.tapAndWait(find.text('プレイリスト'));
    await tester.tapAndWait(find.text('寝る前'));
    expect(find.text('夜'), findsOneWidget);
    await tester.tapAndWait(find.byTooltip('プレイリストのメニュー'));
    await tester.tapAndWait(find.text('ファイルに書き出す'));
    final file = utf8.decode(app.files.saved['寝る前.m3u8']!);
    expect(file, contains('/music/夜.mp3'));

    await tester.tapAndWait(find.byTooltip('プレイリストのメニュー'));
    await tester.tapAndWait(find.text('削除'));
    expect(find.text('寝る前'), findsNothing);
    await tester.tapAndWait(find.text('元に戻す'));
    expect(find.text('寝る前'), findsOneWidget);
  });

  testWidgets('プレイリストを続きから、または最初から再生できる', (tester) async {
    final app = await _open(
      tester,
      documents: {
        'playlists.json': jsonEncode({
          'playlists': [
            {
              'id': '1',
              'name': '通勤',
              'paths': ['/music/朝.mp3', '/music/昼.mp3', '/music/夜.mp3'],
            },
          ],
          'favorites': <String>[],
        }),
        'places.json': jsonEncode({
          '1': {'path': '/music/昼.mp3', 'ms': 83000},
        }),
      },
    );
    await tester.tapAndWait(find.text('プレイリスト'));
    await tester.tapAndWait(find.text('通勤'));
    expect(find.text('続き：昼（1:23）'), findsOneWidget);
    await tester.tapAndWait(find.text('続きから再生'));
    expect(app.player.title, '昼');
    expect(app.player.position, const Duration(seconds: 83));
    await tester.tapAndWait(find.text('最初から'));
    expect(app.player.title, '朝');
    expect(app.player.position, Duration.zero);
    expect(find.text('再生'), findsOneWidget);
    expect(find.text('続きから再生'), findsNothing);
  });

  group('プレイリストの画面から曲を追加する', () {
    Future<_App> openAddSongs(WidgetTester tester) async {
      final app = await _open(tester);
      app.files.picked = (
        name: '通勤.m3u8',
        bytes: utf8.encode('/music/昼.mp3\n'),
      );
      await tester.tapAndWait(find.text('プレイリスト'));
      await tester.tapAndWait(find.byTooltip('ファイルから取り込む'));
      await tester.tapAndWait(find.text('通勤'));
      await tester.tapAndWait(find.byTooltip('曲を追加'));
      return app;
    }

    List<Object?> saved(_App app) {
      final json = jsonDecode(app.store.documents['playlists.json']!) as Map;
      return ((json['playlists'] as List).single as Map)['paths'] as List;
    }

    testWidgets('検索して、タップで1曲ずつ入れられる', (tester) async {
      final app = await openAddSongs(tester);
      expect(find.text('追加済み'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '月');
      await tester.pump();
      expect(find.text('朝'), findsNothing);
      await tester.tapAndWait(find.text('夜'));
      expect(saved(app), ['/music/昼.mp3', '/music/夜.mp3']);
      expect(find.text('追加済み'), findsOneWidget);
      await tester.tapAndWait(find.text('元に戻す'));
      expect(saved(app), ['/music/昼.mp3']);
    });

    testWidgets('長押しで複数選び、検索し直しても選択が残る', (tester) async {
      final app = await openAddSongs(tester);
      await tester.longPress(find.text('夜'));
      await tester.pumpAndSettle();
      expect(find.text('1曲を選択中'), findsOneWidget);
      await tester.tapAndWait(find.text('昼'));
      expect(find.text('1曲を選択中'), findsOneWidget, reason: '追加済みは選べない');
      await tester.enterText(find.byType(TextField), '花');
      await tester.pump();
      await tester.tapAndWait(find.text('朝'));
      expect(saved(app), ['/music/昼.mp3'], reason: '選択中のタップでは追加しない');
      await tester.tapAndWait(find.text('2曲を追加'));
      expect(saved(app), ['/music/昼.mp3', '/music/夜.mp3', '/music/朝.mp3']);
      expect(find.textContaining('選択中'), findsNothing);
    });

    testWidgets('まとめて選択でき、戻る操作では選択だけをやめる', (tester) async {
      await openAddSongs(tester);
      await tester.longPress(find.text('朝'));
      await tester.pumpAndSettle();
      await tester.tapAndWait(find.byTooltip('表示中の曲をすべて選択'));
      expect(find.text('2曲を追加'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('「通勤」に追加'), findsOneWidget);
      expect(find.text('2曲を追加'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byTooltip('曲を追加'), findsOneWidget);
    });

    testWidgets('保存に失敗したら、選択を残す', (tester) async {
      final app = await openAddSongs(tester);
      await tester.longPress(find.text('朝'));
      await tester.pumpAndSettle();
      app.store.failWrites = true;
      await tester.tapAndWait(find.text('1曲を追加'));
      expect(find.text('保存できませんでした'), findsOneWidget);
      expect(find.text('1曲を選択中'), findsOneWidget);
    });
  });

  testWidgets('プレイリストを取り込み、見つからない曲を知らせる', (tester) async {
    final app = await _open(tester);
    app.files.picked = (
      name: 'ドライブ.m3u8',
      bytes: utf8.encode('#EXTM3U\n/music/昼.mp3\n/music/海.mp3\n'),
    );
    await tester.tapAndWait(find.text('プレイリスト'));
    await tester.tapAndWait(find.byTooltip('ファイルから取り込む'));
    expect(find.text('1曲は取り込めませんでした'), findsOneWidget);
    expect(find.textContaining('海.mp3'), findsOneWidget);
    await tester.tapAndWait(find.text('閉じる'));
    expect(find.text('ドライブ'), findsOneWidget);
  });

  testWidgets('再生の記録を、全期間から月まで絞り込める', (tester) async {
    String play(String title, DateTime at) => jsonEncode({
      'path': '/music/$title.mp3',
      'at': at.millisecondsSinceEpoch,
    });
    await _open(
      tester,
      documents: {
        'plays.jsonl': [
          play('夜', DateTime(2026, 11, 3)),
          play('夜', DateTime(2026, 11, 3)),
          play('朝', DateTime(2027, 1, 4)),
        ].join('\n'),
      },
    );
    await tester.tapAndWait(find.text('プレイリスト'));
    await tester.tapAndWait(find.text('再生の記録'));
    expect(find.text('2027年1月'), findsOneWidget);
    expect(find.text('朝'), findsOneWidget);
    expect(find.text('夜'), findsNothing);
    await tester.tapAndWait(find.byTooltip('前の期間'));
    expect(find.text('この期間の記録はありません。'), findsOneWidget);

    await tester.tapAndWait(find.text('全期間'));
    await tester.tapAndWait(find.bySemanticsLabel('2026年 2回'));
    await tester.tapAndWait(find.bySemanticsLabel('11月 2回'));
    expect(find.text('2026年11月'), findsOneWidget);
    await tester.tapAndWait(find.bySemanticsLabel('3日 2回'));
    expect(find.text('3日 2回'), findsOneWidget);
    await tester.tapAndWait(find.text('夜'));
    expect(find.byTooltip('一時停止'), findsOneWidget);
  });

  testWidgets('似た曲を探せる', (tester) async {
    await _open(tester);
    await tester.tapAndWait(find.byTooltip('「朝」のメニュー'));
    await tester.tapAndWait(find.text('似た曲を探す'));
    expect(find.text('昼'), findsOneWidget);
    expect(find.text('夜'), findsNothing);
  });

  testWidgets('速度とピッチを別々に変えられる', (tester) async {
    final app = await _open(tester);
    await tester.openPlayer();
    await tester.tapAndWait(find.text('速度・ピッチ'));
    await tester.tapAndWait(find.byTooltip('速度を上げる'));
    await tester.tapAndWait(find.byTooltip('ピッチ（半音）を下げる'));
    expect(app.player.speed, closeTo(1.05, 1e-9));
    expect(app.player.semitones, -1);
    expect(find.text('1.05倍'), findsOneWidget);
  });

  group('歌詞', () {
    final timed = [
      for (var i = 0; i < 40; i++) '[00:${'${i + 10}'.padLeft(2, '0')}.00]$i行目',
    ].join('\n');

    Future<_App> openLyrics(WidgetTester tester, String? lyrics) async {
      final device = FakeDevice(_library);
      if (lyrics != null) device.songLyrics['朝'] = lyrics;
      final app = await _open(tester, device: device);
      await tester.openPlayer();
      await tester.tapAndWait(find.byTooltip('歌詞を表示'));
      return app;
    }

    Color? color(WidgetTester tester, String text) =>
        tester.widget<Text>(find.text(text)).style?.color;

    bool visible(WidgetTester tester, String text) => tester
        .getRect(find.byType(LyricsView))
        .contains(tester.getCenter(find.text(text)));

    testWidgets('再生に合わせて進み、行を押すとそこから再生する', (tester) async {
      final app = await openLyrics(tester, timed);
      expect(visible(tester, '30行目'), isFalse);
      app.player.advance(const Duration(seconds: 40));
      await tester.pumpAndSettle();
      expect(visible(tester, '30行目'), isTrue);
      expect(color(tester, '30行目'), isNot(color(tester, '29行目')));
      await tester.tapAndWait(find.byTooltip('一時停止'));
      await tester.tapAndWait(find.text('29行目'));
      expect(app.player.position, const Duration(seconds: 39));
      expect(app.player.isPlaying, isTrue);
      expect(color(tester, '29行目'), isNot(color(tester, '30行目')));
    });

    testWidgets('自分で動かしている間は、勝手に戻さない', (tester) async {
      final app = await openLyrics(tester, timed);
      app.player.advance(const Duration(seconds: 40));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(LyricsView), const Offset(0, 2000));
      await tester.pumpAndSettle();
      app.player.advance(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(visible(tester, '0行目'), isTrue);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(visible(tester, '31行目'), isTrue);
    });

    testWidgets('途中で開いても、今の行から表示する', (tester) async {
      final app = await openLyrics(tester, timed);
      await tester.tapAndWait(find.byTooltip('ジャケットを表示'));
      app.player.advance(const Duration(seconds: 45));
      await tester.tapAndWait(find.byTooltip('一時停止'));
      await tester.tapAndWait(find.byTooltip('歌詞を表示'));
      expect(visible(tester, '35行目'), isTrue);
    });

    testWidgets('曲が変わると、歌詞も変わる', (tester) async {
      final app = await openLyrics(tester, timed);
      app.device.songLyrics['昼'] = '昼の歌';
      await tester.tapAndWait(find.byTooltip('前の曲'));
      expect(find.text('昼の歌'), findsOneWidget);
    });

    testWidgets('見つからないときは、フォルダーを選べる', (tester) async {
      final app = await openLyrics(tester, null);
      app.device.lyricsInFolder = {'朝': '朝の歌'};
      await tester.tapAndWait(find.text('フォルダーを選ぶ'));
      expect(find.text('朝の歌'), findsOneWidget);
    });
  });

  group('移動した曲', () {
    final copy = song('夜', artist: '月', folder: '/new', size: 7);

    Future<_App> favoriteAndMove(
      WidgetTester tester, {
      required List<Song> then,
    }) async {
      final app = await _open(tester);
      await tester.tapAndWait(find.text('夜'));
      await tester.tapAndWait(find.text('夜').last);
      await tester.tapAndWait(find.byTooltip('お気に入りに追加'));
      await tester.tapAndWait(find.byType(CloseButton));
      app.device.songs = then;
      await tester.tapAndWait(find.byTooltip('設定'));
      await tester.scrollUntilVisible(find.text('端末の曲を読み込み直す'), 100);
      await tester.tapAndWait(find.text('端末の曲を読み込み直す'));
      await tester.tapAndWait(find.byType(BackButton));
      return app;
    }

    List<Object?> favorites(_App app) =>
        (jsonDecode(app.store.documents['playlists.json']!) as Map)['favorites']
            as List;

    testWidgets('引き継いだことを知らせる', (tester) async {
      final app = await _open(tester);
      await tester.tapAndWait(find.text('夜'));
      await tester.tapAndWait(find.text('夜').last);
      await tester.tapAndWait(find.byTooltip('お気に入りに追加'));
      await tester.tapAndWait(find.byType(CloseButton));
      app.device.songs = [..._library.take(2), copy];
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('移動した1曲を、プレイリストなどに引き継ぎました'), findsOneWidget);
      expect(favorites(app), ['/new/夜.mp3']);
      await tester.pumpAndSettle(const Duration(seconds: 1));
    });

    testWidgets('決められないときは、案内から選べる', (tester) async {
      final app = await favoriteAndMove(
        tester,
        then: [
          ..._library.take(2),
          copy,
          song('夜', artist: '月', folder: '/other', size: 7),
        ],
      );
      await tester.tapAndWait(find.text('移動したかもしれない曲が1曲あります'));
      expect(favorites(app), ['/music/夜.mp3']);
      await tester.tapAndWait(find.text('/other/夜.mp3'));
      expect(favorites(app), ['/other/夜.mp3']);
      expect(find.text('確かめる曲はありません。'), findsOneWidget);
      await tester.tapAndWait(find.byType(BackButton));
      expect(find.textContaining('移動したかもしれない'), findsNothing);
    });

    testWidgets('記録のある曲にまとめるときは、先に確認する', (tester) async {
      Song night(String folder) =>
          song('夜', artist: '月', folder: folder, size: 7);
      final app = await _open(
        tester,
        device: FakeDevice([night('/a'), night('/b')]),
        documents: {
          'playlists.json': jsonEncode({
            'playlists': <Object>[],
            'favorites': ['/a/夜.mp3', '/b/夜.mp3'],
          }),
        },
      );
      app.device.songs = [night('/new')];
      await tester.tapAndWait(find.byTooltip('設定'));
      await tester.scrollUntilVisible(find.text('端末の曲を読み込み直す'), 100);
      await tester.tapAndWait(find.text('端末の曲を読み込み直す'));
      await tester.tapAndWait(find.byType(BackButton));
      await tester.tapAndWait(find.text('移動したかもしれない曲が2曲あります'));

      await tester.tapAndWait(find.text('/new/夜.mp3').first);
      expect(favorites(app), ['/new/夜.mp3', '/b/夜.mp3']);
      await tester.tapAndWait(find.text('/new/夜.mp3'));
      expect(find.text('1曲にまとめますか？'), findsOneWidget);
      await tester.tapAndWait(find.text('やめる'));
      expect(favorites(app), ['/new/夜.mp3', '/b/夜.mp3']);
      await tester.tapAndWait(find.text('/new/夜.mp3'));
      await tester.tapAndWait(find.text('まとめる'));
      expect(favorites(app), ['/new/夜.mp3']);
      expect(find.text('確かめる曲はありません。'), findsOneWidget);
    });
  });

  testWidgets('再生中の曲だけの速度を決めて、消せる', (tester) async {
    final app = await _open(tester);
    await tester.openPlayer();
    await tester.tapAndWait(find.text('速度・ピッチ'));
    await tester.tapAndWait(find.text('この曲'));
    await tester.tapAndWait(find.byTooltip('速度を上げる'));
    expect(app.player.speed, closeTo(1.05, 1e-9));
    await tester.tapAndWait(find.text('全体'));
    expect(find.text('今は「この曲」の設定で再生しています。'), findsOneWidget);
    await tester.tapAndWait(find.byTooltip('速度を下げる'));
    expect(app.player.speed, closeTo(1.05, 1e-9));
    await tester.tapAndWait(find.text('この曲（設定あり）'));
    await tester.tapAndWait(find.text('この曲の設定を消す'));
    expect(app.player.speed, closeTo(0.95, 1e-9));
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('0.95倍 ±0'), findsOneWidget);
  });

  testWidgets('アルバムの画面から、アルバムの速度を決められる', (tester) async {
    final app = await _open(tester);
    await tester.tapAndWait(find.text('アルバム'));
    await tester.tapAndWait(find.text('一日'));
    await tester.tapAndWait(find.byTooltip('アルバムの速度・ピッチ'));
    await tester.tapAndWait(find.byTooltip('速度を上げる'));
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(app.player.speed, 1);
    await tester.tapAndWait(find.text('昼'));
    expect(app.player.speed, closeTo(1.05, 1e-9));
  });

  testWidgets('イコライザーを調整し、名前をつけて保存できる', (tester) async {
    final app = await _open(tester);
    await tester.openPlayer();
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tapAndWait(finder);
    }

    await tap(find.text('イコライザー'));
    await tap(find.text('イコライザーを使う'));
    expect(app.player.curve, isNull);
    await tap(find.text('低音を強める'));
    expect(app.player.curve![60], 6);
    expect(find.text('名前をつけて保存'), findsNothing);

    await tester.ensureVisible(find.byType(Slider).last);
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(find.byType(Slider).last));
    await tester.drag(find.byType(Slider).last, const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(app.player.curve![14000], -10);
    await tap(find.text('名前をつけて保存'));
    await tester.enterText(find.byType(TextField), '自分用');
    await tester.pump();
    await tester.tapAndWait(find.text('決定'));
    await tap(find.text('平ら'));
    expect(app.player.curve, isNull);
    await tap(find.text('自分用'));
    expect(app.player.curve![14000], -10);

    await tap(find.byTooltip('「自分用」を消す'));
    await tester.tapAndWait(find.text('消す'));
    expect(find.text('自分用'), findsNothing);
    expect(app.player.curve![14000], -10);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('イコライザー：オン'), findsOneWidget);
  });

  testWidgets('音量の揃え方を選べる', (tester) async {
    final app = await _open(tester);
    await tester.tapAndWait(find.byTooltip('設定'));
    await tester.tapAndWait(find.text('アルバムごと'));
    final saved = jsonDecode(app.store.documents['settings.json']!) as Map;
    expect(saved['levelingUnit'], 'album');
    await tester.tapAndWait(find.text('音量を揃える'));
    expect(find.text('アルバムごと'), findsNothing);
  });

  testWidgets('Android Autoを使うかどうかを選べる', (tester) async {
    final app = await _open(tester);
    await tester.tapAndWait(find.byTooltip('設定'));
    await tester.scrollUntilVisible(find.text('Android Autoで使う'), 100);
    await tester.pumpAndSettle();
    await tester.tapAndWait(find.text('Android Autoで使う'));
    final saved = jsonDecode(app.store.documents['settings.json']!) as Map;
    expect(saved['androidAuto'], isTrue);
  });

  testWidgets('曲を重ねる長さを選べる', (tester) async {
    final app = await _open(tester);
    await tester.tapAndWait(find.text('朝'));
    await tester.tapAndWait(find.byTooltip('設定'));
    await tester.scrollUntilVisible(find.text('6秒'), 100);
    await tester.pumpAndSettle();
    await tester.tapAndWait(find.text('6秒'));
    final saved = jsonDecode(app.store.documents['settings.json']!) as Map;
    expect(saved['crossfadeSeconds'], 6);
  });

  testWidgets('バックアップを保存し、確認のうえで復元できる', (tester) async {
    final app = await _open(tester);
    Future<void> favorite(String tooltip) async {
      await tester.tapAndWait(find.text('夜').last);
      await tester.tapAndWait(find.byTooltip(tooltip));
      await tester.tapAndWait(find.byType(CloseButton));
    }

    Future<void> openBackup() async {
      await tester.tapAndWait(find.byTooltip('設定'));
      await tester.scrollUntilVisible(find.text('バックアップから復元'), 100);
      await tester.pumpAndSettle();
    }

    List<Object?> favorites() =>
        (jsonDecode(app.store.documents['playlists.json']!) as Map)['favorites']
            as List;

    await tester.tapAndWait(find.text('夜'));
    await favorite('お気に入りに追加');
    await openBackup();
    await tester.tapAndWait(find.text('バックアップを保存'));
    expect(find.text('バックアップを保存しました'), findsOneWidget);
    final file = app.files.saved['音楽帖_2027-01-05.json']!;
    await tester.tapAndWait(find.byType(BackButton));
    await favorite('お気に入りから外す');
    expect(favorites(), isEmpty);

    await openBackup();
    app.files.picked = (name: 'x.json', bytes: utf8.encode('{}'));
    await tester.tapAndWait(find.text('バックアップから復元'));
    expect(find.textContaining('音楽帖のバックアップではない'), findsOneWidget);

    app.files.picked = (name: 'x.json', bytes: file);
    await tester.tapAndWait(find.text('バックアップから復元'));
    expect(find.textContaining('お気に入り 1曲'), findsOneWidget);
    await tester.tapAndWait(find.text('やめる'));
    expect(favorites(), isEmpty);
    await tester.tapAndWait(find.text('バックアップから復元'));
    await tester.tapAndWait(find.text('置き換える'));
    expect(favorites(), ['/music/夜.mp3']);
    await tester.tapAndWait(find.text('元に戻す'));
    expect(favorites(), isEmpty);
  });

  for (final (name, size, scale) in [
    ('横向き', const Size(740, 360), 1.0),
    ('小さい画面で文字が大きい', const Size(320, 640), 1.5),
  ]) {
    testWidgets('$nameでも、はみ出さない', (tester) async {
      await _open(
        tester,
        documents: {
          'plays.jsonl': jsonEncode({
            'path': '/music/朝.mp3',
            'at': DateTime(2027, 1, 4).millisecondsSinceEpoch,
          }),
        },
      );
      await tester.openPlayer();
      tester.view.physicalSize = size;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tapAndWait(find.byTooltip('歌詞を表示'));
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('再生リスト'));
      await tester.tapAndWait(find.text('再生リスト'));
      expect(tester.takeException(), isNull);
      await tester.tapAndWait(find.byType(BackButton));
      await tester.tapAndWait(find.byType(CloseButton));
      expect(tester.takeException(), isNull);
      await tester.tapAndWait(find.text('プレイリスト'));
      await tester.scrollUntilVisible(find.text('再生の記録'), 50);
      await tester.ensureVisible(find.text('再生の記録'));
      await tester.pumpAndSettle();
      await tester.tapAndWait(find.text('再生の記録'));
      await tester.scrollUntilVisible(find.textContaining('最も多い日'), 50);
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(find.text('年'), -50);
      await tester.tapAndWait(find.text('年'));
      await tester.scrollUntilVisible(find.textContaining('最も多い月'), 50);
      expect(tester.takeException(), isNull);
    });
  }
}
