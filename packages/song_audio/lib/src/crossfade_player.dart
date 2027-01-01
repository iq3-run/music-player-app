import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:song_audio/src/song_player.dart';

/// Lets the end of a song overlap with the start of the next one.
///
/// One deck plays the whole list, as if it were alone. Shortly before a song
/// ends, a second deck gets the same list, starts at the next song and takes
/// over; the first one only plays its song to the end. So the song that is
/// heard is never touched, and without crossfading there is no second deck.
class CrossfadePlayer implements SongPlayer {
  new(this._newDeck);

  final FadingDeck Function() _newDeck;

  late FadingDeck _active = _listenTo(_newDeck());

  /// The other deck: idle, getting ready, or fading out.
  FadingDeck? _spare;
  Future<void> _stopped = Future.value();

  final _ids = StreamController<String>.broadcast(sync: true);
  final _playings = StreamController<bool>.broadcast(sync: true);
  final _positions = StreamController<Duration>.broadcast(sync: true);
  final _errors = StreamController<Object>.broadcast(sync: true);
  final List<StreamSubscription<void>> _subscriptions = [];

  List<PlayerItem> _items = const [];
  String? _currentId;
  bool _playing = false;

  Duration _crossfade = Duration.zero;
  PlayerRepeat _repeat = PlayerRepeat.off;
  double _speed = 1;
  double _semitones = 0;
  double _gain = 0;
  Map<double, double>? _curve;

  /// Commands in progress; no song may take over in the middle of one.
  int _busy = 0;

  /// Set while the spare deck gets ready and until it is used. Another value
  /// means that what it got ready for no longer holds.
  Object? _preparation;
  ({String id, Duration? duration})? _next;

  /// The song that is followed by one that can't be played. That one is left
  /// to the normal course of things, which reports it.
  String? _noFadeAfter;

  Timer? _fading;
  int _ticks = 0;

  /// The active deck was told to play but hasn't said that it does.
  bool _starting = false;

  static const _tick = Duration(milliseconds: 50);
  static const _timeToPrepare = Duration(seconds: 5);

  /// Less than this is not worth it.
  static const _shortestFade = Duration(milliseconds: 500);

  FadingDeck _listenTo(FadingDeck deck) {
    // Once per deck: just_audio's position streams never end.
    _subscriptions.addAll([
      deck.currentIds.listen((id) => _onId(deck, id)),
      deck.playing.listen((playing) => _onPlaying(deck, playing: playing)),
      deck.positions.listen((position) => _onPosition(deck, position)),
      deck.errors.listen((e) {
        if (identical(deck, _active)) _errors.add(e);
      }),
    ]);
    return deck;
  }

  void _onId(FadingDeck deck, String id) {
    if (!identical(deck, _active) || id == _currentId) return;
    _currentId = id;
    _forgetNext();
    _ids.add(id);
  }

  void _onPlaying(FadingDeck deck, {required bool playing}) {
    if (!identical(deck, _active)) {
      // It reached its end, or a call came in.
      if (!playing && _fading != null) _endFade();
      return;
    }
    if (_starting && !playing) return;
    _starting = false;
    if (!playing) _endFade();
    _tellPlaying(playing);
  }

  void _tellPlaying(bool playing) {
    if (playing == _playing) return;
    _playing = playing;
    _playings.add(playing);
  }

  void _onPosition(FadingDeck deck, Duration position) {
    if (!identical(deck, _active)) return;
    _positions.add(position);
    _considerNext(position);
  }

  int? get _nextIndex {
    final current = _items.indexWhere((i) => i.id == _currentId);
    if (current < 0 || _repeat == PlayerRepeat.one) return null;
    if (current + 1 < _items.length) return current + 1;
    return _repeat == PlayerRepeat.all && _items.length > 1 ? 0 : null;
  }

  void _considerNext(Duration position) {
    if (_crossfade == Duration.zero ||
        _fading != null ||
        _busy > 0 ||
        !_playing ||
        _noFadeAfter == _currentId) {
      return;
    }
    final duration = _active.duration;
    final index = _nextIndex;
    if (duration == null || index == null) return;
    final left = duration - position;
    // No song fades in and out at the same time.
    final longest = _shorter(_crossfade * _speed, duration ~/ 2);
    if (left > longest + _timeToPrepare * _speed) return;
    if (_preparation == null) return unawaited(_prepare(index));
    final next = _next;
    if (next == null || left < _shortestFade * _speed) return;
    final length = next.duration == null
        ? longest
        : _shorter(longest, next.duration! ~/ 2);
    if (left <= length) _startNext(next.id, left);
  }

  static Duration _shorter(Duration a, Duration b) => a < b ? a : b;

  Future<void> _prepare(int index) async {
    final preparation = _preparation = Object();
    final items = _items;
    final deck = _spare ??= _listenTo(_newDeck());
    try {
      await _stopped;
      await deck.setFade(0);
      await deck.setRepeat(_repeat);
      await deck.setSpeed(_speed);
      await deck.setPitch(_semitones);
      await deck.setGain(_gain);
      await deck.setEqualizer(_curve);
      if (preparation != _preparation) return;
      final duration = await deck.load(items, index: index);
      if (preparation != _preparation) return;
      _next = (id: items[index].id, duration: duration);
    } on Object catch (e) {
      debugPrint('No crossfade: $e');
      if (preparation != _preparation) return;
      _forgetNext();
      _noFadeAfter = _currentId;
    }
  }

  void _forgetNext() {
    _preparation = null;
    _next = null;
  }

  void _startNext(String id, Duration length) {
    final ending = _active;
    _active = _spare!;
    _spare = ending;
    _forgetNext();
    _currentId = id;
    _starting = true;
    _ticks = 0;
    _fading = Timer.periodic(_tick, (_) => _fade(ending, length));
    _run(_active.play);
    // Or it would go on with the next song too.
    _run(() async {
      await ending.setRepeat(PlayerRepeat.off);
      await ending.replaceOthers(before: const [], after: const []);
    });
    _ids.add(id);
  }

  void _fade(FadingDeck ending, Duration length) {
    final left = (ending.duration ?? Duration.zero) - ending.position;
    final progress = 1 - left.inMicroseconds / length.inMicroseconds;
    // In case the song got stuck.
    final isLate = _tick * ++_ticks > length * 2 + const Duration(seconds: 2);
    if (progress >= 1 || isLate) return _endFade();
    // Keeps the two together about as loud as one.
    final angle = max(0, progress) * pi / 2;
    _run(() => ending.setFade(cos(angle)));
    _run(() => _active.setFade(sin(angle)));
  }

  void _endFade() {
    if (_fading == null) return;
    _fading!.cancel();
    _fading = null;
    _run(() => _active.setFade(1));
    _stopSpare();
  }

  /// Merely paused, it could start to sound again after a call.
  void _stopSpare() {
    final spare = _spare;
    if (spare != null) _stopped = _try(spare.stop);
  }

  static void _run(Future<void> Function() action) => unawaited(_try(action));

  static Future<void> _try(Future<void> Function() action) async {
    try {
      await action();
    } on Object catch (e) {
      debugPrint('Crossfading: $e');
    }
  }

  Future<T> _command<T>(Future<T> Function() command) async {
    _busy++;
    try {
      return await command();
    } finally {
      _busy--;
    }
  }

  /// Also for the song that is about to start, but not for the one that ends:
  /// that one keeps its own sound.
  Future<void> _adjust(Future<void> Function(FadingDeck) change) async {
    if (_preparation != null) _run(() => change(_spare!));
    await change(_active);
  }

  @override
  void setCrossfade(Duration length) {
    if (length == _crossfade) return;
    _crossfade = length;
    if (length == Duration.zero && _preparation != null) {
      _forgetNext();
      _stopSpare();
    }
  }

  @override
  Future<Duration?> load(
    List<PlayerItem> items, {
    int index = 0,
    Duration position = Duration.zero,
  }) => _command(() {
    _endFade();
    _forgetNext();
    _noFadeAfter = null;
    _items = [...items];
    return _active.load(items, index: index, position: position);
  });

  @override
  Future<void> replaceOthers({
    required List<PlayerItem> before,
    required List<PlayerItem> after,
  }) => _command(() {
    _forgetNext();
    _noFadeAfter = null;
    _items = [...before, ..._items.where((i) => i.id == _currentId), ...after];
    return _active.replaceOthers(before: before, after: after);
  });

  @override
  Future<void> play() => _command(() => _active.play());

  @override
  Future<void> pause() => _command(() async {
    _endFade();
    await _active.pause();
    _starting = false;
    _tellPlaying(false);
  });

  @override
  Future<void> seek(Duration position, {int? index}) => _command(() {
    _endFade();
    if (index != null) _forgetNext();
    return _active.seek(position, index: index);
  });

  @override
  Future<void> setRepeat(PlayerRepeat repeat) {
    _repeat = repeat;
    _forgetNext();
    return _active.setRepeat(repeat);
  }

  @override
  Future<void> setSpeed(double speed) {
    _speed = speed;
    return _adjust((deck) => deck.setSpeed(speed));
  }

  @override
  Future<void> setPitch(double semitones) {
    _semitones = semitones;
    return _adjust((deck) => deck.setPitch(semitones));
  }

  @override
  Future<void> setGain(double db) {
    _gain = db;
    return _adjust((deck) => deck.setGain(db));
  }

  @override
  Future<void> setEqualizer(Map<double, double>? curve) {
    _curve = curve;
    return _adjust((deck) => deck.setEqualizer(curve));
  }

  @override
  Duration get position => _active.position;

  @override
  Stream<Duration> get positions => _positions.stream;

  @override
  Stream<String> get currentIds => _ids.stream;

  @override
  Stream<bool> get playing => _playings.stream;

  @override
  Stream<Object> get errors => _errors.stream;

  @override
  Future<void> dispose() async {
    _fading?.cancel();
    for (final s in _subscriptions) {
      unawaited(s.cancel());
    }
    await _active.dispose();
    await _spare?.dispose();
  }
}
