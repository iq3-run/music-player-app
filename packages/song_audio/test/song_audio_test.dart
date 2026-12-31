import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:song_audio/song_audio.dart';

void main() {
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
