import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:song_audio/song_audio.dart';

void main() {
  test('イコライザーの曲線を、端末の音域に合わせて読む', () {
    final points = {60.0: 6.0, 240.0: 0.0, 14000.0: -4.0};
    expect(gainAt(points, 60), 6);
    expect(gainAt(points, 120), closeTo(3, 1e-9), reason: '1オクターブ上は半分');
    expect(gainAt(points, 31), 6);
    expect(gainAt(points, 16000), -4);
    expect(gainAt(const {}, 100), 0);
  });

  group('音量の調整幅', () {
    test('大きい曲は下げる', () {
      const loud = Loudness(lufs: -8, peakDb: 0);
      expect(loud.gainFor(-14), -6);
    });

    test('小さい曲は、音割れしない範囲で上げる', () {
      expect(const Loudness(lufs: -20, peakDb: -10).gainFor(-14), 6);
      expect(const Loudness(lufs: -20, peakDb: -3).gainFor(-14), 2);
      expect(const Loudness(lufs: -20, peakDb: 0).gainFor(-14), 0);
    });

    test('アルバムは、長さで重みをつけて1曲のように扱う', () {
      Loudness album(List<(double?, double, int)> songs) => Loudness.ofAlbum([
        for (final (lufs, peak, minutes) in songs)
          (
            loudness: Loudness(lufs: lufs, peakDb: peak),
            duration: Duration(minutes: minutes),
          ),
      ]);
      expect(album([(-10, -3, 2), (-10, -1, 5)]).lufs, closeTo(-10, 1e-9));
      // A tenth of the energy for half of the time.
      expect(album([(-10, -3, 3), (-20, -9, 3)]).lufs, closeTo(-12.6, 0.01));
      expect(album([(-10, -3, 9), (-20, -9, 1)]).lufs, closeTo(-10.41, 0.01));
      expect(album([(-10, -3, 3), (-20, -2, 3)]).peakDb, -2);
      expect(album([(-10, -3, 3), (null, -90, 3)]).lufs, closeTo(-10, 1e-9));
      expect(album([(null, -90, 3)]).lufs, isNull);
      expect(album([]).gainFor(-14), 0);
    });

    test('無音なら変えない', () {
      expect(const Loudness(lufs: null, peakDb: -90).gainFor(-14), 0);
    });
  });

  group('曲の情報', () {
    Song song(Map<String, Object?> tags) => Song.fromJson({
      'path': '/storage/emulated/0/Download/track01.mp3',
      'uri': 'content://media/external/audio/media/42',
      'durationMs': 1000,
      ...tags,
    });

    test('不明なタグは空として扱い、曲名はファイル名で補う', () {
      final s = song({'artist': '<unknown>', 'title': '', 'year': 0});
      expect(s.artist, isNull);
      expect(s.year, isNull);
      expect(s.title, 'track01');
    });

    test('フォルダー名がアルバム名になっている曲は、ジャケットを共有しない', () {
      expect(song({'album': 'Download', 'albumId': 7}).artworkKey, 'song-42');
      expect(song({'album': '春の歌', 'albumId': 7}).artworkKey, 'album-7');
    });

    test('保存して読み戻せる', () {
      final s = song({'title': 'A', 'genre': 'Jazz', 'track': 3});
      expect(Song.fromJson(s.toJson()).toJson(), s.toJson());
    });
  });

  group('歌詞', () {
    List<(int?, String)> lines(String text) => [
      for (final l in Lyrics.parse(text).lines)
        (l.time?.inMilliseconds, l.text),
    ];

    test('時刻の順に並べ、時刻が複数ある行は繰り返す', () {
      expect(
        lines(
          '[ti:春]\r\n[00:10.50][1:05]サビ\r\n[00:02.5]<00:02.50>は<00:03.00>る\r\n'
          '[00:08:123]\r\n',
        ),
        [(2500, 'はる'), (8123, ''), (10500, 'サビ'), (65000, 'サビ')],
      );
    });

    test('同じ時刻の行と、時刻のない続きの行は、まとめる', () {
      expect(lines('作詞 花\n[00:01.00]Hello\n[00:01.00]こんにちは\n\n続き'), [
        (0, '作詞 花'),
        (1000, 'Hello\nこんにちは\n続き'),
      ]);
    });

    test('全体の時刻のずれを反映する', () {
      expect(lines('[offset:+500]\n[00:00.20]A\n[00:02.00]B'), [
        (0, 'A'),
        (1500, 'B'),
      ]);
    });

    test('時刻がなければ、そのままの文章として読む', () {
      expect(lines('\n一番 [x2]\n\n二番\n'), [
        (null, '一番 [x2]'),
        (null, ''),
        (null, '二番'),
      ]);
      expect(Lyrics.parse('一番').indexAt(Duration.zero), -1);
    });

    test('再生位置の行が分かる', () {
      final lyrics = Lyrics.parse('[00:01.00]A\n[00:02.00]B');
      int at(int ms) => lyrics.indexAt(Duration(milliseconds: ms));
      expect([at(999), at(1000), at(1999), at(9000)], [-1, 0, 0, 1]);
    });
  });

  test('Androidからの応答を読み取る', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('song_audio');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          ..setMockMethodCallHandler(
            channel,
            (call) async => switch (call.method) {
              'scan' => [
                <Object?, Object?>{
                  'path': '/a.mp3',
                  'uri': 'content://1',
                  'title': 'A',
                  'durationMs': 5,
                },
              ],
              'measureLoudness' => <Object?, Object?>{
                'lufs': null,
                'peakDb': -80.0,
              },
              _ => null,
            },
          );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    const device = AndroidDeviceMusic();
    final song = (await device.scan()).single;
    expect(song.title, 'A');
    expect((await device.measureLoudness(song)).lufs, isNull);
    expect(await device.artwork(song), isNull);
  });
}
