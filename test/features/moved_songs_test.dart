import 'dart:convert';

import 'package:app_kit/app_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_player/features/library/library_controller.dart';
import 'package:music_player/features/loudness/loudness_controller.dart';
import 'package:music_player/features/moved_songs/moved_songs_controller.dart';
import 'package:music_player/features/moved_songs/moves.dart';
import 'package:music_player/features/playback/play_history.dart';
import 'package:music_player/features/playback/playback_controller.dart';
import 'package:music_player/features/playlists/playlists_controller.dart';
import 'package:music_player/features/settings/settings_controller.dart';
import 'package:song_audio/song_audio.dart';

import '../fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('同じ曲を見分ける', () {
    List<String> found(Song missing, List<Song> added) => [
      for (final m in findMoves([missing], added)) m.to.path,
    ];
    final old = song('朝', artist: '花', album: '春', size: 100);

    test('別のフォルダーに移した曲を見つける', () {
      expect(
        found(old, [
          song('朝', artist: '花', album: '春', size: 100, folder: '/new'),
          song('昼', artist: '花', album: '春', size: 100, folder: '/new'),
        ]),
        ['/new/朝.mp3'],
      );
    });

    test('大きさ、長さ、アーティストのどれかが違えば、つながない', () {
      expect(
        found(old, [
          song('朝', artist: '花', album: '春', size: 101, folder: '/a'),
          song('朝', artist: '月', album: '春', size: 100, folder: '/b'),
          song(
            '朝',
            artist: '花',
            album: '春',
            size: 100,
            folder: '/c',
            duration: const Duration(minutes: 4, seconds: 2),
          ),
        ]),
        isEmpty,
      );
    });

    test('大きさが同じなら、長さのわずかな違いは気にしない', () {
      final other = song(
        '朝',
        artist: '花',
        album: '春',
        size: 100,
        folder: '/new',
        duration: const Duration(minutes: 4, milliseconds: 26),
      );
      expect(found(old, [other]), ['/new/朝.mp3']);
    });

    test('大きさを記録していない以前のデータでも、移した曲は見つける', () {
      final older = song('朝', artist: '花', album: '春');
      expect(
        found(older, [
          song('朝', artist: '花', album: '春', size: 100, folder: '/new'),
        ]),
        hasLength(1),
      );
    });

    test('タグのない曲は、名前やフォルダー名が変わっても見つける', () {
      final untagged = song('録音1', album: 'music', size: 9, modifiedAt: 5);
      Song renamed({int modifiedAt = 5}) => song(
        '会議',
        album: 'rec',
        size: 9,
        modifiedAt: modifiedAt,
        folder: '/x/rec',
      );
      expect(found(untagged, [renamed()]), ['/x/rec/会議.mp3']);
      expect(
        found(untagged, [renamed(modifiedAt: 6)]),
        isEmpty,
        reason: '同じ長さの別の録音かもしれない',
      );
    });

    test('複数あれば、場所の近いほうを選び、決まらなければつながない', () {
      Song at(String folder) =>
          song('朝', artist: '花', album: '春', size: 100, folder: folder);
      final before = at('/a/春');
      expect(found(before, [at('/b/春'), at('/b/夏')]), ['/b/春/朝.mp3']);
      expect(found(before, [at('/b/春'), at('/c/春')]), isEmpty);
    });

    test('移動先が1つしかなければ、2曲を同じ曲につながない', () {
      Song at(String folder) =>
          song('朝', artist: '花', album: '春', size: 100, folder: folder);
      List<(String, String)> moves(List<Song> missing, List<Song> added) => [
        for (final m in findMoves(missing, added)) (m.from.path, m.to.path),
      ];
      final (spring, summer) = (at('/a/春'), at('/a/夏'));
      for (final missing in [
        [spring, summer],
        [summer, spring],
      ]) {
        expect(moves(missing, [at('/b/春')]), [
          ('/a/春/朝.mp3', '/b/春/朝.mp3'),
        ], reason: '場所の近いほうだけをつなぐ');
        expect(moves(missing, [at('/b/秋')]), isEmpty, reason: '決まらない');
        expect(moves(missing, [at('/b/春'), at('/b/夏')]), hasLength(2));
      }
    });
  });

  group('引き継ぎ', () {
    final a = song('A', size: 10);
    final b = song('B', size: 20);
    final movedA = song('A', size: 10, folder: '/new', modifiedAt: 2);

    late MemoryDocumentStore store;
    late FakeDevice device;
    late FakePlayer player;
    late ProviderContainer container;

    /// Like opening the app again, with what it saved.
    Future<void> open() async {
      player = FakePlayer();
      container = ProviderContainer.test(
        retry: (_, _) => null,
        overrides: testOverrides(device: device, player: player, store: store),
      );
      await container.read(settingsProvider.future);
      container.listen(playbackProvider, (_, _) {});
      await container.read(playbackProvider.notifier).restored;
    }

    Future<void> scan(List<Song> songs) async {
      device.songs = songs;
      await container.read(libraryProvider.notifier).refresh();
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    Future<List<String>> playlist() async =>
        (await container.read(playlistsProvider.future)).all.single.paths;

    setUp(() async {
      store = MemoryDocumentStore();
      device = FakeDevice()
        ..loudness = {'A': const Loudness(lufs: -10, peakDb: 0)};
      await open();
      await scan([a, b]);
      final playlists = container.read(playlistsProvider.notifier);
      await playlists.create('リスト', [a.path, b.path]);
      await playlists.toggleFavorite(a.path);
      await container.read(playHistoryProvider.notifier).add(a.path);
    });

    test('場所を覚えているデータを、すべて書き換える', () async {
      await container.read(playbackProvider.notifier).playSongs([b, a]);
      await scan([b, movedA]);
      final measured = device.measured.where((t) => t == 'A').length;

      // Both at once, and after a restart.
      for (final restart in [false, true]) {
        if (restart) await open();
        expect(await playlist(), [movedA.path, b.path]);
        final playlists = await container.read(playlistsProvider.future);
        expect(playlists.favorites, [movedA.path]);
        final history = await container.read(playHistoryProvider.future);
        expect(history.recent, [movedA.path]);
        final loudness = await container.read(loudnessProvider.future);
        expect(loudness.of(movedA)?.lufs, -10);
        expect(
          container.read(playbackProvider).queue.entries.last.song.path,
          movedA.path,
        );
      }
      expect(measured, 1);
      expect(await container.read(missingSongsProvider.future), isEmpty);
    });

    test('再生中の曲が移っても、途切れない', () async {
      await container.read(playbackProvider.notifier).playSongs([a, b]);
      final loads = player.loads;
      await scan([b, movedA]);
      expect(player.loads, loads);
      expect(player.isPlaying, isTrue);
      expect(container.read(playbackProvider).song!.path, movedA.path);
    });

    test('消えた後の読み込みで見つかっても、アプリを開き直していても引き継ぐ', () async {
      await scan([b]);
      expect(await playlist(), [a.path, b.path]);
      await open();
      await scan([b, movedA]);
      expect(await playlist(), [movedA.path, b.path]);
    });

    test('SDカードを外して戻しただけなら、何も変えない', () async {
      await scan([]);
      expect(container.read(unsureMovesProvider), isEmpty);
      await scan([a, b]);
      expect(await playlist(), [a.path, b.path]);
      expect(await container.read(missingSongsProvider.future), isEmpty);
    });

    test('前からある同じ曲には自動でつながず、選んでもらう', () async {
      await scan([a, b, movedA]);
      await scan([b, movedA]);
      expect(await playlist(), [a.path, b.path]);
      final unsure = container.read(unsureMovesProvider).single;
      expect(unsure.candidates.single.path, movedA.path);
      await container
          .read(missingSongsProvider.notifier)
          .link(unsure.missing, unsure.candidates.single);
      expect(await playlist(), [movedA.path, b.path]);
      expect(container.read(unsureMovesProvider), isEmpty);
    });

    test('同じ内容の曲が2つ消えて1つだけ見つかれば、選んでもらう', () async {
      final copy = song('A', size: 10, folder: '/copy');
      await scan([a, b, copy]);
      await container
          .read(playlistsProvider.notifier)
          .toggleFavorite(copy.path);
      await scan([b, movedA]);
      expect(await playlist(), [a.path, b.path]);
      final unsure = container.read(unsureMovesProvider);
      expect({for (final u in unsure) u.missing.path}, {a.path, copy.path});
    });

    test('権限がない間に移しても、許可を戻せば引き継ぐ', () async {
      device.allowed = false;
      await scan([b, movedA]);
      expect(await playlist(), [a.path, b.path]);
      device.allowed = true;
      await scan([b, movedA]);
      expect(await playlist(), [movedA.path, b.path]);
    });

    test('保存に失敗した後でファイルを元に戻しても、一覧は正しい', () async {
      store.failWrites = true;
      await scan([b, movedA]);
      store.failWrites = false;
      await scan([a, b]);
      expect(container.read(libraryProvider).value!.byPath, contains(a.path));
      expect(await playlist(), [a.path, b.path]);
    });

    test('保存に失敗したら、次の読み込みでやり直す', () async {
      store.failWrites = true;
      await scan([b, movedA]);
      expect(
        container.read(libraryProvider).value!.byPath,
        contains(movedA.path),
      );
      store.failWrites = false;
      await scan([b, movedA]);
      expect(await playlist(), [movedA.path, b.path]);
      final saved = jsonDecode(store.documents['library.json']!) as List;
      expect(saved, hasLength(2));
    });
  });
}
