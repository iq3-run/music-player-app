import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:song_audio/song_audio.dart';
import 'package:song_audio/src/crossfade_player.dart';

/// Plays in the time of the test.
class _Deck implements FadingDeck {
  new(this.lengths) {
    Timer.periodic(const Duration(milliseconds: 50), (timer) {
      if (isDisposed) return timer.cancel();
      if (isPlaying) _advance(const Duration(milliseconds: 50));
    });
  }

  /// In seconds, by id. What is missing can't be played.
  final Map<String, int> lengths;
  final _ids = StreamController<String>.broadcast(sync: true);
  final _playing = StreamController<bool>.broadcast(sync: true);
  final _positions = StreamController<Duration>.broadcast(sync: true);

  List<String> items = [];
  int index = 0;
  bool isPlaying = false;
  bool isStopped = true;
  bool isDisposed = false;
  double fade = 1;
  double gain = 0;
  double speed = 1;
  PlayerRepeat repeat = PlayerRepeat.off;
  final List<String> heard = [];

  String get current => items[index];

  void _advance(Duration time) {
    if (fade > 0 && heard.lastOrNull != current) heard.add(current);
    position += time * speed;
    if (position >= duration!) {
      if (index + 1 < items.length) {
        index++;
        position = Duration.zero;
        _ids.add(current);
      } else {
        interrupt();
      }
    }
    _positions.add(position);
  }

  /// As a call does.
  void interrupt() {
    isPlaying = false;
    _playing.add(false);
  }

  @override
  Duration position = Duration.zero;

  @override
  Duration? get duration => Duration(seconds: lengths[current]!);

  @override
  Future<Duration?> load(
    List<PlayerItem> items, {
    int index = 0,
    Duration position = Duration.zero,
  }) async {
    this.items = [for (final i in items) i.id];
    this.index = index;
    this.position = position;
    isStopped = false;
    if (!lengths.containsKey(current)) throw Exception('cannot play');
    _ids.add(current);
    return duration;
  }

  @override
  Future<void> replaceOthers({
    required List<PlayerItem> before,
    required List<PlayerItem> after,
  }) async {
    final playing = current;
    items = [
      for (final i in before) i.id,
      playing,
      for (final i in after) i.id,
    ];
    index = before.length;
  }

  @override
  Future<void> play() async {
    isPlaying = true;
    _playing.add(true);
  }

  @override
  Future<void> pause() async => interrupt();

  @override
  Future<void> stop() async {
    isStopped = true;
    interrupt();
  }

  @override
  Future<void> seek(Duration position, {int? index}) async {
    this.position = position;
    if (index == null) return;
    this.index = index;
    _ids.add(current);
  }

  @override
  Future<void> setFade(double level) async => fade = level;

  @override
  Future<void> setGain(double db) async => gain = db;

  @override
  Future<void> setSpeed(double speed) async => this.speed = speed;

  @override
  Future<void> setRepeat(PlayerRepeat repeat) async => this.repeat = repeat;

  @override
  Future<void> setPitch(double semitones) async {}

  @override
  Future<void> setEqualizer(Map<double, double>? curve) async {}

  @override
  Stream<Duration> get positions => _positions.stream;

  @override
  Stream<String> get currentIds => _ids.stream;

  @override
  Stream<bool> get playing => _playing.stream;

  @override
  Stream<Object> get errors => const Stream.empty();

  @override
  Future<void> dispose() async => isDisposed = true;
}

List<PlayerItem> _items(String ids) => [
  for (final id in ids.split('')) (id: id, uri: Uri.parse('content://$id')),
];

void main() {
  late List<_Deck> decks;
  late CrossfadePlayer player;
  late List<String> ids;
  late List<bool> playing;

  /// Plays A, B and C, overlapping by 4 seconds.
  Future<void> start(
    WidgetTester tester, {
    Map<String, int> lengths = const {'A': 30, 'B': 30, 'C': 30, 'D': 30},
    String songs = 'ABC',
  }) async {
    decks = [];
    player = CrossfadePlayer(() {
      decks.add(_Deck(lengths));
      return decks.last;
    });
    addTearDown(player.dispose);
    ids = [];
    playing = [];
    player.currentIds.listen(ids.add);
    player.playing.listen(playing.add);
    player.setCrossfade(const Duration(seconds: 4));
    await player.load(_items(songs));
    await player.play();
  }

  /// The decks' timers must end within the test.
  void testPlayer(String name, Future<void> Function(WidgetTester) body) =>
      testWidgets(name, (tester) async {
        await body(tester);
        await player.dispose();
        await tester.pump(const Duration(seconds: 1));
      });

  Future<void> pass(WidgetTester tester, double seconds) async {
    for (var i = 0; i < seconds * 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testPlayer('曲の終わりに次の曲を重ね、止まったと伝えずに移る', (tester) async {
    await start(tester);
    await pass(tester, 25.8);
    expect(ids, ['A']);
    await pass(tester, 2.2);
    expect(ids, ['A', 'B']);
    final [a, b] = decks;
    expect((a.isPlaying, b.isPlaying), (true, true));
    expect(a.fade, closeTo(0.7, 0.05));
    expect(b.fade, closeTo(0.7, 0.05));
    expect(player.position, b.position);

    await pass(tester, 2.5);
    expect(a.isStopped, isTrue);
    expect(b.fade, 1);
    expect(a.heard, ['A'], reason: '役目を終えた側は、次の曲を鳴らさない');
    expect(playing, [true]);

    await pass(tester, 60);
    expect(ids, ['A', 'B', 'C']);
    expect(playing, [true, false]);
  });

  testPlayer('重ねない設定では、2つ目を使わない', (tester) async {
    await start(tester);
    player.setCrossfade(Duration.zero);
    await pass(tester, 91);
    expect(decks, hasLength(1));
    expect(ids, ['A', 'B', 'C']);
  });

  testPlayer('重ねている間に止めると、両方止まり、再開は新しい曲だけ', (tester) async {
    await start(tester);
    await pass(tester, 28);
    await player.pause();
    expect(decks.map((d) => d.isPlaying), [false, false]);
    await player.play();
    await pass(tester, 1);
    expect(decks.map((d) => d.isPlaying), [false, true]);
    expect(decks[1].fade, 1);
  });

  testPlayer('重ねている間に着信があっても、前の曲は休ませる', (tester) async {
    await start(tester);
    await pass(tester, 28);
    for (final deck in decks) {
      deck.interrupt();
    }
    expect(decks.first.isStopped, isTrue);
    expect(decks.last.isStopped, isFalse);
    expect(playing, [true, false]);
  });

  testPlayer('重ねる準備の後に並べ替えても、新しい順で移る', (tester) async {
    await start(tester);
    await pass(tester, 24);
    await player.replaceOthers(before: const [], after: _items('DB'));
    await pass(tester, 4);
    expect(ids, ['A', 'D']);
    await pass(tester, 30);
    expect(ids, ['A', 'D', 'B']);
  });

  testPlayer('重ねている間に曲を選ぶと、すぐにその曲だけになる', (tester) async {
    await start(tester);
    await pass(tester, 28);
    await player.seek(Duration.zero, index: 2);
    await pass(tester, 1);
    expect(ids.last, 'C');
    expect(decks.map((d) => d.isPlaying), [false, true]);
    expect(decks.last.fade, 1);
  });

  testPlayer('音量と速度は新しい曲にだけ効き、次の準備にも引き継ぐ', (tester) async {
    await start(tester);
    await player.setGain(-3);
    await player.setSpeed(2);
    await pass(tester, 11.5);
    expect(ids, ['A', 'B'], reason: '2倍速でも、実際の時間で4秒重ねる');
    final [a, b] = decks;
    expect((b.gain, b.speed), (-3, 2));
    await player.setGain(-9);
    await player.setSpeed(1);
    expect((a.gain, a.speed), (-3, 2));
    expect((b.gain, b.speed), (-9, 1));
    await pass(tester, 27);
    expect(ids.last, 'C');
    expect((a.gain, a.speed), (-9, 1));
  });

  testPlayer('短い曲は、短く重ねる', (tester) async {
    await start(tester, lengths: {'A': 30, 'B': 4, 'C': 30});
    await pass(tester, 27.5);
    expect(ids, ['A']);
    await pass(tester, 1);
    expect(ids, ['A', 'B']);
    await pass(tester, 2.5);
    expect(ids, ['A', 'B', 'C']);
  });

  testPlayer('次の曲を開けないときは、最後まで鳴らしてから普通に移る', (tester) async {
    await start(tester, songs: 'AXB');
    await pass(tester, 29.5);
    expect(ids, ['A']);
    expect(decks.first.isPlaying, isTrue);
    expect(decks.first.fade, 1);
  });

  testPlayer('リピートに合わせて、先頭に重ねる、または重ねない', (tester) async {
    await start(tester, songs: 'AB');
    await player.setRepeat(PlayerRepeat.one);
    await pass(tester, 28);
    expect(ids, ['A']);
    await player.setRepeat(PlayerRepeat.all);
    await player.seek(const Duration(seconds: 20), index: 1);
    await pass(tester, 8);
    expect(ids, ['A', 'B', 'A']);
  });
}
