import 'package:app_kit/app_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_player/features/backup/backup.dart';
import 'package:music_player/features/backup/backup_controller.dart';
import 'package:music_player/features/library/library_controller.dart';
import 'package:music_player/features/playback/play_history.dart';
import 'package:music_player/features/playback/playback_controller.dart';
import 'package:music_player/features/playlists/places.dart';
import 'package:song_audio/src/song.dart';

import '../fakes.dart';

final List<Song> _songs = [for (final t in 'ABCD'.split('')) song(t)];
final List<Song> _others = [song('X'), song('Y')];

class _App {
  new([MemoryDocumentStore? store]) : store = store ?? MemoryDocumentStore() {
    container = ProviderContainer.test(
      retry: (_, _) => null,
      overrides: testOverrides(
        device: device,
        player: player,
        store: this.store,
      ),
    );
  }

  final MemoryDocumentStore store;
  final device = FakeDevice([..._songs, ..._others]);
  final player = FakePlayer();
  late final ProviderContainer container;

  Future<PlaybackController> start() async {
    await container.read(libraryProvider.notifier).refresh();
    container.listen(playbackProvider, (_, _) {});
    final playback = container.read(playbackProvider.notifier);
    await playback.restored;
    return playback;
  }

  (String, Duration) get now => (player.title, player.position);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const minute = Duration(minutes: 1);

  test('別の曲を聴いた後も、プレイリストごとに続きから再生する', () async {
    final app = _App();
    final playback = await app.start();
    await playback.playSongs(_songs, playlist: 'p');
    app.player
      ..finish()
      ..advance(minute);
    await playback.playSongs(_others, playlist: 'q');
    app.player.advance(minute * 2);
    await playback.playSongs([_songs[3]]);

    await playback.resumePlaylist(_songs, 'p');
    expect(app.now, ('B', minute));
    expect(app.player.titles, ['A', 'B', 'C', 'D']);
    expect(app.player.isPlaying, isTrue);
    await playback.resumePlaylist(_others, 'q');
    expect(app.now, ('X', minute * 2));
  });

  test('アプリを開き直しても覚えている', () async {
    final app = _App();
    final playback = await app.start();
    await playback.playSongs(_songs, playlist: 'p', start: 2);
    app.player.advance(minute);
    await playback.playSongs(_others);
    await pumpEventQueue();

    final reopened = _App(app.store);
    await (await reopened.start()).resumePlaylist(_songs, 'p');
    expect(reopened.now, ('C', minute));
  });

  test('シャッフル中の位置は覚えず、前の続きを残す', () async {
    final app = _App();
    final playback = await app.start();
    await playback.playSongs(_songs, playlist: 'p', start: 1);
    app.player.advance(minute);
    await playback.playSongs(_songs, playlist: 'p', shuffle: true);
    app.player
      ..finish()
      ..advance(minute * 2);
    await playback.pause();
    await playback.resumePlaylist(_songs, 'p', shuffle: false);
    expect(app.now, ('B', minute));
  });

  test('間に入れた別の曲の位置は、プレイリストの続きにしない', () async {
    final app = _App();
    final playback = await app.start();
    await playback.playSongs(_songs, playlist: 'p');
    await playback.enqueue(_others, next: true);
    await Future<void>.delayed(const Duration(milliseconds: 350));
    app.player
      ..advance(minute * 4)
      ..finish()
      ..advance(minute);
    expect(app.player.title, 'X');
    await playback.pause();
    await playback.resumePlaylist(_songs, 'p');
    expect(app.now, ('B', Duration.zero));
  });

  test('続きから再生しても、同じ1回を2度数えない', () async {
    final app = _App();
    final playback = await app.start();
    await playback.playSongs(_songs, playlist: 'p');
    app.player.advance(minute);
    await playback.playSongs(_others);
    await playback.resumePlaylist(_songs, 'p');
    app.player.advance(minute);
    await pumpEventQueue();
    final history = await app.container.read(playHistoryProvider.future);
    expect([for (final p in history.plays) p.path], [_songs[0].path]);
  });

  test('続きがないときは、最初から始める', () {
    Place at(int i, Duration position) =>
        (path: _songs[i].path, position: position);
    expect(resumePoint(_songs, null), isNull);
    expect(resumePoint(_songs, at(0, const Duration(seconds: 2))), isNull);
    expect(resumePoint(_songs, at(3, minute * 4)), isNull, reason: '全部聴いた');
    expect(resumePoint(_others, at(1, minute)), isNull, reason: '外した曲');
    expect(resumePoint(_songs, at(1, minute * 4)), (
      start: 2,
      position: Duration.zero,
    ));
    expect(resumePoint(_songs.reversed.toList(), at(1, minute)), (
      start: 2,
      position: minute,
    ), reason: '並べ替えても同じ曲から');
  });

  test('移動した曲とバックアップでも引き継ぐ', () async {
    final app = _App();
    await app.start();
    final places = app.container.read(placesProvider.notifier);
    await places.remember('p', (path: _songs[1].path, position: minute));
    final moved = song('B', folder: '/new');
    await places.relink([(from: _songs[1], to: moved)]);
    final expected = {'p': (path: moved.path, position: minute)};
    expect(await app.container.read(placesProvider.future), expected);

    final backups = app.container.read(backupProvider);
    final file = (await backups.create()).write();
    await places.remember('p', (path: _songs[0].path, position: minute));
    final restored = await backups.restore(Backup.read(file));
    expect(await app.container.read(placesProvider.future), expected);
    await restored.undo();
    expect(
      (await app.container.read(placesProvider.future))['p']!.path,
      _songs[0].path,
    );
  });
}
