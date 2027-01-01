import 'dart:convert';

import 'package:app_kit/app_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_player/features/library/library_controller.dart';
import 'package:music_player/features/loudness/loudness_controller.dart';
import 'package:music_player/features/playback/audio_handler.dart';
import 'package:music_player/features/playback/play_history.dart';
import 'package:music_player/features/playback/playback_controller.dart';
import 'package:music_player/features/settings/settings_controller.dart';
import 'package:music_player/features/sound/profiles.dart';
import 'package:music_player/features/sound/sound.dart';
import 'package:music_player/features/sound/sound_controller.dart';
import 'package:song_audio/song_audio.dart';

import '../fakes.dart';

final List<Song> _songs = [for (final t in 'ABCDEF'.split('')) song(t)];

class _Setup {
  new({MemoryDocumentStore? store, List<Song>? songs, FakeDevice? device})
    : store = store ?? MemoryDocumentStore(),
      device = device ?? FakeDevice(songs ?? _songs) {
    container = ProviderContainer.test(
      retry: (_, _) => null,
      overrides: testOverrides(
        device: this.device,
        player: player,
        store: this.store,
      ),
    );
  }

  final MemoryDocumentStore store;
  final FakeDevice device;
  final player = FakePlayer();
  late final ProviderContainer container;

  Future<PlaybackController> start() async {
    await container.read(settingsProvider.future);
    await container.read(libraryProvider.notifier).refresh();
    container.listen(playbackProvider, (_, _) {});
    final playback = container.read(playbackProvider.notifier);
    await settle();
    return playback;
  }

  PlaybackState get state => container.read(playbackProvider);
  List<String> get order => [for (final e in state.queue.entries) e.song.title];

  /// Longer than the time the player's reports are ignored for.
  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 350));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('選んだ曲から再生し、曲が終わると次へ進む', () async {
    final s = _Setup();
    final playback = await s.start();
    await playback.playSongs(_songs, start: 2);
    expect(s.player.title, 'C');
    expect(s.state.playing, isTrue);
    s.player.finish();
    expect(s.state.song!.title, 'D');
  });

  test('並べ替え、追加、取り外しをしても、再生中の曲は途切れない', () async {
    final s = _Setup();
    final playback = await s.start();
    await playback.playSongs(_songs.sublist(0, 4), start: 1);
    final loads = s.player.loads;
    await playback.move(3, 0);
    await playback.enqueue([_songs[4]], next: true);
    await playback.enqueue([_songs[5]], next: false);
    await playback.removeAt(1);
    expect(s.order, ['D', 'B', 'E', 'C', 'F']);
    expect(s.player.titles, s.order);
    expect(s.player.title, 'B');
    expect(s.player.loads, loads);
  });

  test('並べ替えの直後に曲が終わっても、表示がずれない', () async {
    final s = _Setup();
    final playback = await s.start();
    await playback.playSongs(_songs);
    await playback.move(5, 1);
    s.player.finish();
    await s.settle();
    expect(s.state.song!.title, 'F');
  });

  test('再生中の曲を外すと、次の曲へ移る', () async {
    final s = _Setup();
    final playback = await s.start();
    await playback.playSongs(_songs, start: 5);
    await playback.removeAt(5);
    expect(s.state.song!.title, 'E');
    expect(s.player.title, 'E');
    await playback.clearOthers();
    await playback.removeAt(0);
    expect(s.state.song, isNull);
    expect(s.state.playing, isFalse);
  });

  test('シャッフルをやめると、元の順に戻る', () async {
    final s = _Setup();
    final playback = await s.start();
    await playback.playSongs(_songs, start: 2);
    await playback.setShuffle(on: true);
    expect(s.order.first, 'C');
    expect(s.order, isNot(['C', 'A', 'B', 'D', 'E', 'F']));
    expect(s.player.titles, s.order);
    await playback.enqueue([song('追加')], next: true);
    await playback.setShuffle(on: false);
    expect(s.order, ['A', 'B', 'C', '追加', 'D', 'E', 'F']);
    expect(s.state.song!.title, 'C');
  });

  test('「前の曲」は、少し進んでいれば曲の頭に戻す', () async {
    final s = _Setup();
    final playback = await s.start();
    await playback.playSongs(_songs, start: 1);
    s.player.advance(const Duration(seconds: 10));
    await playback.previous();
    expect(s.player.title, 'B');
    expect(s.player.position, Duration.zero);
    await playback.previous();
    expect(s.player.title, 'A');
  });

  test('最後の曲の次は、全曲リピートのときだけ先頭に戻る', () async {
    final s = _Setup();
    final playback = await s.start();
    await playback.playSongs(_songs, start: 5);
    await playback.next();
    expect(s.player.title, 'F');
    await playback.setRepeat(PlayerRepeat.all);
    await playback.next();
    expect(s.player.title, 'A');
  });

  test('10秒送りは、曲の範囲を超えない', () async {
    final s = _Setup();
    final playback = await s.start();
    await playback.playSongs(_songs);
    await playback.seekBy(const Duration(seconds: -10));
    expect(s.player.position, Duration.zero);
    await playback.seek(const Duration(minutes: 9));
    expect(s.player.position, _songs.first.duration);
  });

  test('アプリを開き直すと、続きから再生できる', () async {
    final first = _Setup();
    var playback = await first.start();
    await playback.playSongs(_songs, start: 1);
    await first.container
        .read(soundProvider.notifier)
        .put(const GeneralTarget(), const Sound(speed: 1.25, semitones: -2));
    await playback.setRepeat(PlayerRepeat.all);
    await playback.setShuffle(on: true);
    first.player.advance(const Duration(seconds: 42));
    await playback.pause();

    // One of the songs has been deleted meanwhile.
    final second = _Setup(store: first.store, songs: _songs.sublist(1));
    playback = await second.start();
    expect(second.order, [...first.order]..remove('A'));
    expect(second.player.title, 'B');
    expect(second.player.position, const Duration(seconds: 42));
    expect(second.player.isPlaying, isFalse);
    expect(second.player.speed, 1.25);
    expect(second.player.semitones, -2);
    expect(second.player.repeat, PlayerRepeat.all);
    await playback.enqueue([song('新')], next: false);
    final ids = {for (final e in second.state.queue.entries) e.id};
    expect(ids, hasLength(second.order.length));
  });

  test('壊れた再生リストの記録があっても使える', () async {
    final s = _Setup(
      store: MemoryDocumentStore()..documents['queue.json'] = '{',
    );
    final playback = await s.start();
    await playback.playSongs(_songs);
    expect(s.player.title, 'A');
  });

  test('再生できない曲は飛ばし、続くようなら止まる', () async {
    final s = _Setup();
    s.player.broken = {'A', 'B'};
    final playback = await s.start();
    await playback.playSongs(_songs);
    await s.settle();
    expect(s.state.song!.title, 'C');
    expect(s.state.playing, isTrue);
    expect(s.state.failedTitle, 'B');

    s.player.broken = {..._songs.map((s) => s.title)};
    await playback.playSongs(_songs);
    await s.settle();
    expect(s.state.playing, isFalse);
    expect(s.state.song!.title, 'E');
    s.player.broken = {};
    await playback.play();
    expect(s.state.playing, isTrue);
  });

  group('音量を揃える', () {
    test('曲ごとに調整し、設定を切ると元に戻す', () async {
      final device = FakeDevice(_songs)
        ..loudness = {
          'A': const Loudness(lufs: -8, peakDb: 0),
          'B': const Loudness(lufs: -20, peakDb: -7),
        };
      final s = _Setup(device: device);
      final playback = await s.start();
      await playback.playSongs(_songs);
      await s.settle();
      expect(s.player.gain, -6);
      s.player.finish();
      expect(s.player.gain, 6);
      s.player.finish();
      expect(s.player.gain, 0, reason: '分析できない曲はそのまま');
      await playback.jumpTo(0);
      await s.container
          .read(settingsProvider.notifier)
          .edit((x) => x.copyWith(levelVolume: false));
      expect(s.player.gain, 0);
    });

    group('アルバム', () {
      // As one: about -12.6 LUFS, so -1.4 dB. By song: -4 and +2 dB.
      const loud = Loudness(lufs: -10, peakDb: -1);
      const quiet = Loudness(lufs: -20, peakDb: -3);
      final album = [
        song('A', album: '春', albumId: 1, track: 1),
        song('B', album: '春', albumId: 1, track: 2),
      ];
      final other = song('X');
      final asAlbum = closeTo(-1.4, 0.01);

      Future<(_Setup, PlaybackController)> start({
        LevelingUnit unit = LevelingUnit.auto,
        List<Song>? songs,
        Map<String, Loudness> loudness = const {'A': loud, 'B': quiet},
      }) async {
        final s = _Setup(
          device: FakeDevice(songs ?? [...album, other])..loudness = loudness,
        );
        final playback = await s.start();
        await s.container
            .read(settingsProvider.notifier)
            .edit((x) => x.copyWith(levelingUnit: unit));
        await s.settle();
        return (s, playback);
      }

      test('自動では、順番に聴くときだけ曲どうしの差を残す', () async {
        final (s, playback) = await start();
        await playback.playSongs(album);
        expect(s.player.gain, asAlbum);
        s.player.finish();
        expect(s.player.gain, asAlbum);

        await playback.playSongs([album[1], album[0]]);
        expect(s.player.gain, closeTo(2, 1e-9), reason: '逆の順');
        await playback.playSongs([album[0], other, album[1]]);
        expect(s.player.gain, closeTo(-4, 1e-9), reason: '間に別の曲');
        await playback.playSongs(album, shuffle: true);
        expect(s.player.gain, isNot(asAlbum));
      });

      test('再生リストを編集しても、曲の途中では変えない', () async {
        final (s, playback) = await start();
        await playback.playSongs(album);
        await playback.enqueue([other], next: true);
        await playback.setShuffle(on: true);
        expect(s.player.gain, asAlbum);
        await playback.setShuffle(on: false);
        await playback.jumpTo(0);
        expect(s.player.gain, closeTo(-4, 1e-9));
      });

      test('設定で、いつも曲ごと、いつもアルバムごとにできる', () async {
        final (s, playback) = await start(unit: LevelingUnit.song);
        await playback.playSongs(album);
        expect(s.player.gain, closeTo(-4, 1e-9));
        await s.container
            .read(settingsProvider.notifier)
            .edit((x) => x.copyWith(levelingUnit: LevelingUnit.album));
        expect(s.player.gain, asAlbum);
        await playback.playSongs([album[1]]);
        expect(s.player.gain, asAlbum);
      });

      test('小さいアルバムは、最も大きいピークが音割れしない範囲で上げる', () async {
        final (s, playback) = await start(
          loudness: const {
            'A': Loudness(lufs: -24, peakDb: -4),
            'B': Loudness(lufs: -24, peakDb: -20),
          },
        );
        await playback.playSongs(album, start: 1);
        expect(s.player.gain, closeTo(3, 1e-9));
      });

      test('分析できない曲は、上げない', () async {
        final (s, playback) = await start(
          loudness: const {'A': Loudness(lufs: -24, peakDb: -20)},
        );
        await playback.playSongs(album);
        expect(s.player.gain, closeTo(10, 1e-9));
        s.player.finish();
        expect(s.player.gain, 0);
      });

      test('タグのない曲を、フォルダーごとのアルバムとして扱わない', () async {
        final loose = [
          song('A', album: 'music', albumId: 9),
          song('B', album: 'music', albumId: 9),
        ];
        final (s, playback) = await start(
          unit: LevelingUnit.album,
          songs: loose,
        );
        await playback.playSongs(loose);
        expect(s.player.gain, closeTo(-4, 1e-9));
      });
    });

    test('以前の版の設定は、自動として読む', () {
      final json = const Settings(levelingUnit: LevelingUnit.song).toJson();
      expect(Settings.fromJson(json).levelingUnit, LevelingUnit.song);
      json.remove('levelingUnit');
      expect(Settings.fromJson(json).levelingUnit, LevelingUnit.auto);
    });

    test('分析は1曲1回だけ行い、変更された曲はやり直す', () async {
      final loudness = {
        for (final x in _songs) x.title: const Loudness(lufs: -9, peakDb: 0),
      }..remove('F');
      final first = _Setup(device: FakeDevice(_songs)..loudness = loudness);
      await first.start();
      await first.container.read(loudnessProvider.future);
      await first.settle();
      expect(first.device.measured, hasLength(6));

      final second = _Setup(
        store: first.store,
        songs: [..._songs.sublist(1), song('A', modifiedAt: 2)],
      )..device.loudness = loudness;
      await second.start();
      await second.settle();
      expect(second.device.measured, ['A']);
      final state = second.container.read(loudnessProvider).requireValue;
      expect(state.remaining, 0);
    });
  });

  group('曲を重ねる', () {
    const length = Duration(seconds: 6);
    final album = [
      song('A', album: '春', albumId: 1, track: 1),
      song('B', album: '春', albumId: 1, track: 2),
    ];
    final other = song('X');

    Future<(_Setup, PlaybackController)> start() async {
      final s = _Setup(songs: [...album, other]);
      final playback = await s.start();
      expect(s.player.crossfade, Duration.zero, reason: '最初は重ねない');
      await s.container
          .read(settingsProvider.notifier)
          .edit((x) => x.copyWith(crossfade: length));
      return (s, playback);
    }

    test('アルバムの続きの曲には重ねず、別の曲には重ねる', () async {
      final (s, playback) = await start();
      await playback.playSongs([...album, other]);
      expect(s.player.crossfade, Duration.zero);
      s.player.finish();
      expect(s.player.crossfade, length);
      await playback.jumpTo(0);
      await playback.enqueue([other], next: true);
      expect(s.player.crossfade, length);
    });

    test('曲の終わりで止めるときは重ねない', () async {
      final (s, playback) = await start();
      await playback.playSongs([other, ...album]);
      playback.sleepAfterSong();
      expect(s.player.crossfade, Duration.zero);
      playback.cancelSleep();
      expect(s.player.crossfade, length);
    });

    test('以前の版の設定は、重ねないものとして読む', () {
      final json = const Settings(crossfade: length).toJson();
      expect(Settings.fromJson(json).crossfade, length);
      json.remove('crossfadeSeconds');
      expect(Settings.fromJson(json).crossfade, Duration.zero);
    });
  });

  test('30秒以上聴いた曲を1回と数える', () async {
    final s = _Setup();
    final playback = await s.start();
    await playback.playSongs(_songs);
    s.player.advance(const Duration(seconds: 20));
    await playback.next();
    s.player
      ..advance(const Duration(seconds: 31))
      ..advance(const Duration(seconds: 31));
    await s.settle();
    final history = await s.container.read(playHistoryProvider.future);
    expect(history.plays.map((p) => p.path), [_songs[1].path]);
  });

  group('スリープタイマー', () {
    test('時間がたつと止まる', () async {
      final s = _Setup();
      final playback = await s.start();
      await playback.playSongs(_songs);
      playback.sleepIn(const Duration(milliseconds: 50));
      expect(s.state.sleepAt, isNotNull);
      await s.settle();
      expect(s.state.playing, isFalse);
      expect(s.state.sleepAt, isNull);
    });

    for (final repeat in PlayerRepeat.values) {
      test('曲の終わりで止まる（$repeat）', () async {
        final s = _Setup();
        final playback = await s.start();
        await playback.playSongs(_songs);
        await playback.setRepeat(repeat);
        playback.sleepAfterSong();
        s.player.advance(const Duration(minutes: 3, seconds: 59));
        expect(s.state.playing, isTrue);
        s.player.finish();
        await s.settle();
        expect(s.state.playing, isFalse);
        expect(s.state.sleepAfterSong, isFalse);
      });
    }
  });

  test('通知とBluetoothに曲の情報を渡し、操作を受け付ける', () async {
    final s = _Setup(
      songs: [
        song('A', artist: '歌手', album: '盤'),
        song('B'),
      ],
    );
    final playback = await s.start();
    final handler = MusicAudioHandler(s.container);
    await playback.playSongs(s.device.songs);
    await s.settle();
    final item = handler.mediaItem.value!;
    expect((item.title, item.artist, item.album), ('A', '歌手', '盤'));
    expect(item.duration, const Duration(minutes: 4));
    expect(handler.playbackState.value.playing, isTrue);
    await handler.skipToNext();
    await s.settle();
    expect(handler.mediaItem.value!.title, 'B');
    await handler.seek(const Duration(minutes: 1));
    expect(
      handler.playbackState.value.updatePosition,
      const Duration(minutes: 1),
    );
    await handler.pause();
    expect(s.player.isPlaying, isFalse);
    expect(handler.playbackState.value.playing, isFalse);
  });

  test('再生位置は保存し続ける', () async {
    final s = _Setup();
    final playback = await s.start();
    await playback.playSongs(_songs);
    s.player.advance(const Duration(seconds: 12));
    await s.settle();
    final saved = jsonDecode(s.store.documents['position.json']!) as Map;
    expect(saved['ms'], 12000);
  });
}
