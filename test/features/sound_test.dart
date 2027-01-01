import 'dart:convert';

import 'package:app_kit/app_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_player/features/library/library_controller.dart';
import 'package:music_player/features/moved_songs/moved_songs_controller.dart';
import 'package:music_player/features/playback/playback_controller.dart';
import 'package:music_player/features/playlists/playlist.dart';
import 'package:music_player/features/playlists/playlists_controller.dart';
import 'package:music_player/features/sound/equalizer.dart';
import 'package:music_player/features/sound/equalizer_controller.dart';
import 'package:music_player/features/sound/profiles.dart';
import 'package:music_player/features/sound/sound.dart';
import 'package:music_player/features/sound/sound_controller.dart';
import 'package:song_audio/song_audio.dart';

import '../fakes.dart';

Song _onAlbum(String title, int track, {String folder = '/music'}) => song(
  title,
  album: '春',
  albumId: 1,
  track: track,
  size: track,
  folder: folder,
);

final Song _a = _onAlbum('A', 1);
final Song _b = _onAlbum('B', 2);
final Song _x = song('X');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MemoryDocumentStore store;
  late FakeDevice device;
  late FakePlayer player;
  late ProviderContainer container;
  late String list;

  Future<void> open() async {
    player = FakePlayer();
    container = ProviderContainer.test(
      retry: (_, _) => null,
      overrides: testOverrides(device: device, player: player, store: store),
    )..listen(playbackProvider, (_, _) {});
    await container.read(playbackProvider.notifier).restored;
  }

  setUp(() async {
    store = MemoryDocumentStore();
    device = FakeDevice([_a, _b, _x]);
    await open();
    await container.read(libraryProvider.notifier).refresh();
    await container.read(playlistsProvider.notifier).create('走る', [
      _a.path,
      _x.path,
    ]);
    list = container.read(playlistsProvider).value!.all.single.id;
  });

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  Future<void> put(SoundTarget target, double? speed) async {
    await container
        .read(soundProvider.notifier)
        .put(target, speed == null ? null : Sound(speed: speed));
    await settle();
  }

  PlaybackController playback() => container.read(playbackProvider.notifier);
  final album = AlbumTarget([_a.path, _b.path]);

  test('曲、プレイリスト、アルバム、全体の順に、最初の設定だけを使う', () async {
    await playback().playSongs([_a, _x], playlist: list);
    for (final (target, speed) in [
      (const GeneralTarget(), 1.1),
      (album, 1.2),
      (PlaylistTarget(list), 1.3),
      (SongTarget(_a.path), 1.4),
    ]) {
      await put(target, speed);
      expect(player.speed, speed);
    }
    await put(const GeneralTarget(), 0.5);
    expect(player.speed, 1.4);
    await put(SongTarget(_a.path), null);
    expect(player.speed, 1.3);
    expect(container.read(playbackProvider).soundTarget, isA<PlaylistTarget>());
  });

  test('曲が変わると切り替わり、プレイリスト以外から再生すれば使わない', () async {
    await put(PlaylistTarget(list), 1.5);
    await put(album, 0.8);
    await playback().playSongs([_a, _x], playlist: list);
    await playback().enqueue([_b], next: true);
    // The time in which the player's reports are ignored.
    await Future<void>.delayed(const Duration(milliseconds: 350));
    expect(player.speed, 1.5);
    player.finish();
    await settle();
    expect(player.speed, 0.8, reason: '「次に再生」で入れた曲は、プレイリストの曲ではない');
    player.finish();
    await settle();
    expect(player.speed, 1.5);
    await playback().playSongs([_x]);
    await settle();
    expect(player.speed, 1);
  });

  test('開き直しても、プレイリストの設定で再生する', () async {
    await put(PlaylistTarget(list), 1.5);
    await playback().playSongs([_a, _x], playlist: list);
    await open();
    await settle();
    expect(player.title, 'A');
    expect(player.speed, 1.5);
  });

  test('プレイリストを消すと、その設定も使わない', () async {
    await put(PlaylistTarget(list), 1.5);
    await playback().playSongs([_x], playlist: list);
    await container.read(playlistsProvider.notifier).delete(list);
    await settle();
    expect(player.speed, 1);
  });

  test('曲を移しても、後から増えた曲にも、アルバムの設定が効く', () async {
    await put(album, 1.5);
    await put(SongTarget(_b.path), 0.7);
    final moved = [
      _onAlbum('A', 1, folder: '/new'),
      _onAlbum('B', 2, folder: '/new'),
      _onAlbum('C', 3, folder: '/new'),
    ];
    device.songs = moved;
    await container.read(libraryProvider.notifier).refresh();
    for (final (song, speed) in [
      (moved[0], 1.5),
      (moved[1], 0.7),
      (moved[2], 1.5),
    ]) {
      await playback().playSongs([song]);
      await settle();
      expect(player.speed, speed, reason: song.title);
    }
    // Setting it again replaces the old one.
    await put(AlbumTarget([for (final s in moved) s.path]), 1.1);
    expect(container.read(soundProvider).value!.albums, hasLength(1));
  });

  test('設定の値が同じでも、どの対象の設定かは切り替わる', () async {
    const other = 'other';
    await container
        .read(playlistsProvider.notifier)
        .put(Playlist(id: other, name: '歩く', paths: [_a.path]));
    SoundTarget current() => container.read(playbackProvider).soundTarget;

    await put(PlaylistTarget(list), 1.5);
    await put(const PlaylistTarget(other), 1.5);
    await playback().playSongs([_a], playlist: list);
    expect(current(), PlaylistTarget(list));
    await playback().playSongs([_a], playlist: other);
    expect(current(), const PlaylistTarget(other));

    await put(SongTarget(_a.path), 1.5);
    await put(SongTarget(_x.path), 1.5);
    await playback().playSongs([_a]);
    expect(current(), SongTarget(_a.path));
    await playback().playSongs([_x]);
    expect(current(), SongTarget(_x.path));
  });

  test('設定のある曲に別の曲をつなぐ前には、確認がいる', () async {
    final missing = container.read(missingSongsProvider.notifier);
    expect(await missing.hasRecords(_b), isFalse);
    await put(SongTarget(_b.path), 1.5);
    expect(await missing.hasRecords(_b), isTrue);
  });

  test('別の曲につないでも、その曲とアルバムがもともと持つ設定を残す', () {
    const slow = Sound(speed: 0.5);
    const fast = Sound(speed: 2);
    final to = song('X', folder: '/new');
    for (final movedFirst in [true, false]) {
      final songs = {_a.path: slow, to.path: fast};
      final albums = <AlbumSetting<Sound>>[
        (paths: {_a.path, _b.path}, value: slow),
        (paths: {to.path}, value: fast),
      ];
      final profiles = SoundProfiles(
        general: const Sound(),
        songs: movedFirst
            ? songs
            : Map.fromEntries(songs.entries.toList().reversed),
        albums: movedFirst ? albums : albums.reversed.toList(),
      ).relinked([(from: _a, to: to)]);
      expect(profiles.songs, {to.path: fast});
      expect(profiles.of(AlbumTarget([to.path])), fast);
      expect(profiles.of(AlbumTarget([_b.path])), slow);
    }
  });

  test('以前の版で決めた速度とピッチを、全体の設定として引き継ぐ', () async {
    store = MemoryDocumentStore()
      ..documents['queue.json'] = jsonEncode({
        'entries': <Object>[],
        'unshuffled': null,
        'repeat': 'off',
        'speed': 1.25,
        'semitones': -2,
      });
    await open();
    await playback().setRepeat(PlayerRepeat.all);
    await open();
    await settle();
    expect(player.speed, 1.25);
    expect(player.semitones, -2);
  });

  test('保存できなければ、元の設定に戻す', () async {
    store.failWrites = true;
    await expectLater(put(const GeneralTarget(), 2), throwsException);
    await settle();
    expect(player.speed, 1);
  });

  group('イコライザー', () {
    const bass = Equalizer(on: true, gains: [6, 3, 0, 0, -4]);

    Future<void> equalize(SoundTarget target, Equalizer? value) async {
      await container.read(equalizerProvider.notifier).put(target, value);
      await settle();
    }

    test('強めた分だけ音量を下げ、オフにすれば元に戻す', () async {
      await playback().playSongs([_a]);
      final before = player.gain;
      await equalize(const GeneralTarget(), bass);
      expect(player.curve, {60: 6, 230: 3, 910: 0, 3600: 0, 14000: -4});
      expect(player.gain, before - 6);
      await equalize(const GeneralTarget(), bass.copyWith(on: false));
      expect(player.curve, isNull);
      expect(player.gain, before);
    });

    test('速度とは別に、曲やプレイリストの設定を選ぶ', () async {
      await put(SongTarget(_a.path), 1.5);
      await equalize(const GeneralTarget(), bass);
      await equalize(
        PlaylistTarget(list),
        const Equalizer(on: true, gains: [0, 0, 0, 0, 2]),
      );
      await playback().playSongs([_a, _x], playlist: list);
      await settle();
      expect(player.speed, 1.5);
      expect(player.curve![14000], 2);
      expect(player.gain, -2);
      // The song keeps its speed, but follows the equalizer for everything.
      await playback().playSongs([_a]);
      await settle();
      expect(player.speed, 1.5);
      expect(player.curve![60], 6);
    });

    test('開き直しても、曲を移しても残る', () async {
      await equalize(SongTarget(_b.path), bass);
      device.songs = [_a, _x, _onAlbum('B', 2, folder: '/new')];
      await container.read(libraryProvider.notifier).refresh();
      await open();
      await playback().playSongs([device.songs.last]);
      await settle();
      expect(player.curve![60], 6);
      expect(
        await container
            .read(missingSongsProvider.notifier)
            .hasRecords(device.songs.last),
        isTrue,
      );
    });

    test('記録が壊れていても、ほかの設定は使える', () async {
      await put(const GeneralTarget(), 1.5);
      store.documents['equalizer.json'] = '{"general":{"on":true,"gains":[1]}}';
      await open();
      await playback().playSongs([_a]);
      await settle();
      expect(player.speed, 1.5);
      expect(player.curve, isNull);
    });
  });

  test('設定の記録が壊れていても再生できる', () async {
    store.documents['sound.json'] = '{';
    await open();
    await playback().playSongs([_a]);
    expect(player.isPlaying, isTrue);
  });
}
