import 'dart:convert';
import 'dart:typed_data';

import 'package:app_kit/app_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_player/features/backup/backup.dart';
import 'package:music_player/features/backup/backup_controller.dart';
import 'package:music_player/features/library/library.dart';
import 'package:music_player/features/library/library_controller.dart';
import 'package:music_player/features/moved_songs/moved_songs_controller.dart';
import 'package:music_player/features/playback/play_history.dart';
import 'package:music_player/features/playlists/playlists_controller.dart';
import 'package:music_player/features/settings/settings_controller.dart';
import 'package:music_player/features/sound/equalizer.dart';
import 'package:music_player/features/sound/equalizer_controller.dart';
import 'package:music_player/features/sound/profiles.dart';
import 'package:music_player/features/sound/sound.dart';
import 'package:music_player/features/sound/sound_controller.dart';
import 'package:song_audio/song_audio.dart';

import '../fakes.dart';

final Song _a = song('A', size: 10);
final Song _b = song('B', size: 20);
const _bass = Equalizer(on: true, gains: [6, 4, 0, 0, -2]);

class _Phone {
  new(List<Song> songs) : device = FakeDevice(songs) {
    container = ProviderContainer.test(
      retry: (_, _) => null,
      overrides: testOverrides(
        device: device,
        player: FakePlayer(),
        store: store,
      ),
    );
  }

  final FakeDevice device;
  final store = _Store();
  late final ProviderContainer container;

  BackupController get backup => container.read(backupProvider);
  PlaylistsController get playlists =>
      container.read(playlistsProvider.notifier);

  Future<void> scan() =>
      container.read(libraryProvider.notifier).refresh(ask: true);

  /// Everything a backup is about, in short.
  Future<Object> records() async {
    final playlists = await container.read(playlistsProvider.future);
    final history = await container.read(playHistoryProvider.future);
    final settings = await container.read(settingsProvider.future);
    return {
      for (final p in playlists.all) p.name: p.paths,
      'favorites': playlists.favorites,
      'plays': [for (final p in history.plays) p.path],
      'order': settings.order.name,
      'sound': (await container.read(soundProvider.future))
          .toJson((s) => s.toJson()),
      'equalizer': (await container.read(equalizerProvider.future))
          .toJson((e) => e.toJson()),
      'presets': [for (final p in settings.equalizerPresets) p.gains],
    };
  }
}

class _Store extends MemoryDocumentStore {
  /// The document that can't be written.
  String? broken;

  @override
  Future<void> write(String name, String content) async {
    if (name == broken) throw Exception('disk full');
    await super.write(name, content);
  }
}

Future<_Phone> _oldPhone() async {
  final phone = _Phone([_a, _b]);
  await phone.scan();
  await phone.playlists.create('旅', [_b.path, _a.path]);
  await phone.playlists.toggleFavorite(_a.path);
  await phone.container.read(playHistoryProvider.notifier).add(_b.path);
  await phone.container
      .read(settingsProvider.notifier)
      .edit((s) => s.copyWith(order: SongOrder.artist));
  await phone.container
      .read(soundProvider.notifier)
      .put(SongTarget(_a.path), const Sound(speed: 1.5));
  await phone.container
      .read(equalizerProvider.notifier)
      .put(SongTarget(_a.path), _bass);
  await phone.container
      .read(settingsProvider.notifier)
      .edit(
        (s) =>
            s.copyWith(equalizerPresets: [(name: '自分用', gains: _bass.gains)]),
      );
  return phone;
}

Future<_Phone> _newPhone(List<Song> songs) async {
  final phone = _Phone(songs);
  await phone.scan();
  await phone.playlists.create('前からある');
  await phone.container.read(playHistoryProvider.notifier).add('/x.mp3');
  return phone;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Backup> take(_Phone phone) async =>
      Backup.read((await phone.backup.create()).write());

  test('書き出したものを復元すると、今の内容と置き換わる', () async {
    final old = await _oldPhone();
    final backup = await take(old);
    final phone = await _newPhone([_a, _b]);
    final restored = await phone.backup.restore(backup);
    expect(restored.missing, 0);
    expect(await phone.records(), await old.records());
    // As saved, too.
    final json = jsonDecode(phone.store.documents['playlists.json']!) as Map;
    expect(json['playlists'], hasLength(1));
    expect(phone.store.documents['plays.jsonl'], isNot(contains('/x.mp3')));
  });

  test('復元した後も、記録を続けられる', () async {
    final backup = await take(await _oldPhone());
    final phone = await _newPhone([_a, _b]);
    await phone.backup.restore(backup);
    await phone.container.read(playHistoryProvider.notifier).add(_a.path);
    phone.container.invalidate(playHistoryProvider);
    final history = await phone.container.read(playHistoryProvider.future);
    expect(history.plays.map((p) => p.path), [_b.path, _a.path]);
  });

  test('曲の場所が違う端末でも、つなぎ直す', () async {
    final backup = await take(await _oldPhone());
    final phone = await _newPhone([
      song('A', size: 10, folder: '/sd', modifiedAt: 9),
      song('B', size: 20, folder: '/sd', modifiedAt: 9),
    ]);
    expect((await phone.backup.restore(backup)).missing, 0);
    expect(await phone.records(), {
      '旅': ['/sd/B.mp3', '/sd/A.mp3'],
      'favorites': ['/sd/A.mp3'],
      'plays': ['/sd/B.mp3'],
      'order': 'artist',
      'sound': const SoundProfiles(
        general: Sound(),
        songs: {'/sd/A.mp3': Sound(speed: 1.5)},
      ).toJson((s) => s.toJson()),
      'equalizer': const EqualizerProfiles(
        general: Equalizer(),
        songs: {'/sd/A.mp3': _bass},
      ).toJson((e) => e.toJson()),
      'presets': [_bass.gains],
    });
  });

  test('曲を読み込む前に復元しても、読み込んだときにつなぐ', () async {
    final backup = await take(await _oldPhone());
    final phone = _Phone([song('A', size: 10, folder: '/sd')]);
    expect((await phone.backup.restore(backup)).missing, 2);
    await phone.scan();
    expect(await phone.records(), containsPair('favorites', ['/sd/A.mp3']));
    final missing = await phone.container.read(missingSongsProvider.future);
    expect(missing.single.title, 'B');
  });

  test('バックアップにある別の曲には、つながない', () async {
    final copy = song('A', size: 10, folder: '/copy');
    final old = _Phone([_a, copy]);
    await old.scan();
    await old.playlists.create('旅', [_a.path, copy.path]);
    final phone = await _newPhone([_a]);
    final restored = await phone.backup.restore(await take(old));
    expect(restored.missing, 1);
    expect((await phone.records() as Map)['旅'], [_a.path, copy.path]);
  });

  test('見つからない曲の情報も、次のバックアップに残す', () async {
    final backup = await take(await _oldPhone());
    final phone = await _newPhone([]);
    await phone.backup.restore(backup);
    final again = await take(phone);
    expect(again.songs.map((s) => s.title), unorderedEquals(['A', 'B']));
  });

  test('復元を取り消せる', () async {
    final backup = await take(await _oldPhone());
    final phone = await _newPhone([_a]);
    final before = await phone.records();
    final restored = await phone.backup.restore(backup);
    await restored.undo();
    expect(await phone.records(), before);
    expect(await phone.container.read(missingSongsProvider.future), isEmpty);
  });

  for (final name in ['settings.json', 'missing.json']) {
    test('$nameを保存できなければ、全体を元に戻す', () async {
      final backup = await take(await _oldPhone());
      final phone = await _newPhone([_a]);
      final before = await phone.records();
      phone.store.broken = name;
      await expectLater(phone.backup.restore(backup), throwsException);
      expect(await phone.records(), before);
    });
  }

  test('以前の版のバックアップなら、そこにない設定は今のまま残す', () async {
    final text = utf8.decode((await take(await _oldPhone())).write());
    final json = (jsonDecode(text) as Map<String, dynamic>)
      ..remove('sound')
      ..remove('equalizer');
    (json['settings'] as Map).remove('equalizerPresets');
    final phone = await _newPhone([_a, _b]);
    await phone.container
        .read(soundProvider.notifier)
        .put(const GeneralTarget(), const Sound(semitones: 3));
    await phone.container
        .read(equalizerProvider.notifier)
        .put(const GeneralTarget(), _bass);
    await phone.backup.restore(Backup.read(utf8.encode(jsonEncode(json))));
    final sound = await phone.container.read(soundProvider.future);
    expect(sound.general.semitones, 3);
    final equalizer = await phone.container.read(equalizerProvider.future);
    expect(equalizer.general, _bass);
  });

  test('今の記録が壊れていても、復元できる', () async {
    final old = await _oldPhone();
    final backup = await take(old);
    final phone = _Phone([_a, _b]);
    phone.store.documents['playlists.json'] = '{';
    await phone.scan();
    await expectLater(phone.backup.create(), throwsA(anything));
    await phone.backup.restore(backup);
    expect(await phone.records(), await old.records());
  });

  test('読めないファイルは、何も変えずに断る', () async {
    Matcher refusal(String text) => throwsA(
      isA<BackupException>().having((e) => e.message, '', contains(text)),
    );
    Uint8List json(Object? value) => utf8.encode(jsonEncode(value));
    final good =
        jsonDecode(utf8.decode((await take(await _oldPhone())).write())) as Map;

    for (final bytes in [
      Uint8List.fromList([0xFF, 0xFB, 0x90]),
      json([1]),
      json({'app': 'other'}),
      json({...good}..remove('plays')),
      json({
        ...good,
        'playlists': {
          'playlists': <Object>[],
          'favorites': [1],
        },
      }),
    ]) {
      expect(() => Backup.read(bytes), refusal('壊れています'));
    }
    expect(() => Backup.read(json({...good, 'version': 2})), refusal('アプリを更新'));
  });
}
