import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:app_kit/app_kit.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:music_player/features/library/library_controller.dart';
import 'package:music_player/features/loudness/leveling.dart';
import 'package:music_player/features/loudness/loudness_controller.dart';
import 'package:music_player/features/moved_songs/moves.dart';
import 'package:music_player/features/playback/play_history.dart';
import 'package:music_player/features/playback/play_queue.dart';
import 'package:music_player/features/playlists/places.dart';
import 'package:music_player/features/playlists/playlists_controller.dart';
import 'package:music_player/features/settings/settings_controller.dart';
import 'package:music_player/features/sound/equalizer.dart';
import 'package:music_player/features/sound/equalizer_controller.dart';
import 'package:music_player/features/sound/profiles.dart';
import 'package:music_player/features/sound/sound.dart';
import 'package:music_player/features/sound/sound_controller.dart';
import 'package:song_audio/song_audio.dart';

final songPlayerProvider = Provider<SongPlayer>((ref) {
  final player = JustAudioSongPlayer();
  ref.onDispose(player.dispose);
  return player;
});

final randomProvider = Provider<Random>((ref) => Random());

final positionProvider = StreamProvider<Duration>(
  (ref) => ref.watch(songPlayerProvider).positions,
);

@immutable
class PlaybackState {
  const new({
    this.queue = const PlayQueue(),
    this.playing = false,
    this.repeat = PlayerRepeat.off,
    this.sound = const Sound(),
    this.soundTarget = const GeneralTarget(),
    this.equalizer = const Equalizer(),
    this.equalizerTarget = const GeneralTarget(),
    this.sleepAt,
    this.sleepAfterSong = false,
    this.failedTitle,
  });

  final PlayQueue queue;
  final bool playing;
  final PlayerRepeat repeat;

  /// How the current song plays, and where that was set.
  final Sound sound;
  final SoundTarget soundTarget;
  final Equalizer equalizer;
  final SoundTarget equalizerTarget;

  /// When the sleep timer will pause; null if it is not set.
  final DateTime? sleepAt;
  final bool sleepAfterSong;

  /// The last song that could not be played, until another one plays.
  final String? failedTitle;

  Song? get song => queue.current?.song;

  bool get hasNext =>
      queue.after.isNotEmpty ||
      (repeat != PlayerRepeat.off && queue.entries.isNotEmpty);

  PlaybackState copyWith({
    PlayQueue? queue,
    bool? playing,
    PlayerRepeat? repeat,
    Sound? sound,
    SoundTarget? soundTarget,
    Equalizer? equalizer,
    SoundTarget? equalizerTarget,
    DateTime? Function()? sleepAt,
    bool? sleepAfterSong,
    String? Function()? failedTitle,
  }) => PlaybackState(
    queue: queue ?? this.queue,
    playing: playing ?? this.playing,
    repeat: repeat ?? this.repeat,
    sound: sound ?? this.sound,
    soundTarget: soundTarget ?? this.soundTarget,
    equalizer: equalizer ?? this.equalizer,
    equalizerTarget: equalizerTarget ?? this.equalizerTarget,
    sleepAt: sleepAt == null ? this.sleepAt : sleepAt(),
    sleepAfterSong: sleepAfterSong ?? this.sleepAfterSong,
    failedTitle: failedTitle == null ? this.failedTitle : failedTitle(),
  );
}

final playbackProvider = NotifierProvider<PlaybackController, PlaybackState>(
  PlaybackController.new,
);

const _queueDocument = 'queue.json';

/// Apart from the queue, as it changes every few seconds.
const _positionDocument = 'position.json';
const _positionInterval = Duration(seconds: 5);

/// A changed queue makes the player report the wrong song for a moment.
const _settleTime = Duration(milliseconds: 300);

/// "Previous" goes back to the start of the song after this long.
const _restartAfter = Duration(seconds: 3);
const _countsAsPlayed = Duration(seconds: 30);
const _maxFailures = 5;

class PlaybackController extends Notifier<PlaybackState> {
  final _commands = SerialQueue();
  final _writes = SerialQueue();
  late SongPlayer _player;
  late Future<void> _restored;
  int _lastId = 0;

  /// While above 0, the player's reports about the current song are stale.
  int _unsettled = 0;
  String? _reportedId;

  double? _gain;

  /// As the player knows it.
  Sound? _sound;
  Equalizer? _equalizer;

  /// Decided when a song starts: editing the queue must not change the volume
  /// in the middle of it.
  bool _albumInOrder = false;
  Timer? _sleepTimer;
  Duration _savedPosition = Duration.zero;
  Duration _lastPosition = Duration.zero;
  bool _counted = false;
  int _failures = 0;
  String? _failedId;

  @override
  PlaybackState build() {
    _player = ref.watch(songPlayerProvider);
    final subscriptions = [
      _player.currentIds.listen(_onCurrentId),
      _player.playing.listen(_onPlaying),
      _player.positions.listen(_onPosition),
      _player.errors.listen((e) {
        // While loading, the same error comes back from there.
        if (_unsettled == 0) _onFailure(state.queue.current?.id, e);
      }),
    ];
    final lifecycle = AppLifecycleListener(onHide: _savePosition);
    ref
      ..onDispose(() {
        for (final s in subscriptions) {
          unawaited(s.cancel());
        }
      })
      ..onDispose(lifecycle.dispose)
      ..onDispose(() => _sleepTimer?.cancel())
      ..listen(loudnessProvider, (_, _) => _updateGain())
      ..listen(settingsProvider, (_, _) {
        _updateGain();
        _updateCrossfade();
      })
      ..listen(soundProvider, (_, _) => _updateSound())
      ..listen(equalizerProvider, (_, _) => _updateSound())
      ..listen(playlistsProvider, (_, _) => _updateSound())
      ..listen(libraryProvider, (_, library) {
        if (library.value case final l? when state.queue.entries.isNotEmpty) {
          state = state.copyWith(queue: state.queue.updated(l.byPath));
          _updateSound();
          _updateCrossfade();
        }
      });
    _restored = Future(_restore);
    return const PlaybackState();
  }

  /// Completes when what was playing last time is back.
  Future<void> get restored => _restored;

  Song? get _song => state.song;
  String _newId() => '${++_lastId}';

  // Starting something new

  /// Songs from a [playlist] play the way that is set for it.
  Future<void> playSongs(
    List<Song> songs, {
    String? playlist,
    int start = 0,
    Duration position = Duration.zero,
    bool? shuffle,
  }) async {
    if (songs.isEmpty) return;
    await _restored;
    await _rememberPlace();
    var queue = PlayQueue.of(
      songs,
      newId: _newId,
      playlist: playlist,
    ).at(start);
    if (shuffle ?? state.queue.isShuffled) {
      final random = ref.read(randomProvider);
      // Without a chosen song, the first one is left to chance too.
      if (shuffle ?? false) queue = queue.at(random.nextInt(songs.length));
      queue = queue.shuffle(random);
    }
    _failures = 0;
    await _load(queue, position: position, play: true);
  }

  /// Goes on where [playlist] was left, or starts it if there is no such
  /// place. [songs] are those it has now.
  Future<void> resumePlaylist(
    List<Song> songs,
    String playlist, {
    bool? shuffle,
  }) async {
    await _restored;
    // It may be what plays right now.
    await _rememberPlace();
    Place? place;
    try {
      place = (await ref.read(placesProvider.future))[playlist];
    } on Object catch (e) {
      debugPrint('Starting from the beginning: $e');
    }
    final point = resumePoint(songs, place);
    await playSongs(
      songs,
      playlist: playlist,
      start: point?.start ?? 0,
      position: point?.position ?? Duration.zero,
      shuffle: shuffle,
    );
  }

  Future<void> enqueue(List<Song> songs, {required bool next}) async {
    if (songs.isEmpty) return;
    await _restored;
    final wasEmpty = state.queue.entries.isEmpty;
    final queue = state.queue.insert([
      for (final s in songs) (id: _newId(), song: s, playlist: null),
    ], next: next);
    await (wasEmpty ? _load(queue) : _replaceOthers(queue));
  }

  // Controls

  Future<void> play() async {
    await _restored;
    if (state.queue.entries.isEmpty) return;
    if (_failedId == null) {
      await _commands.add(_player.play);
    } else {
      await _load(state.queue, play: true);
    }
  }

  Future<void> pause() async {
    await _restored;
    await _commands.add(_player.pause);
    await _savePosition();
  }

  Future<void> toggle() => state.playing ? pause() : play();

  Future<void> seek(Duration position) async {
    final end = _song?.duration ?? Duration.zero;
    final target = position < Duration.zero
        ? Duration.zero
        : (position > end ? end : position);
    await _commands.add(() => _player.seek(target));
    await _savePosition();
  }

  Future<void> seekBy(Duration change) => seek(_player.position + change);

  Future<void> next() async {
    await _restored;
    final queue = state.queue;
    if (queue.after.isNotEmpty) {
      await jumpTo(queue.index + 1);
    } else if (state.repeat != PlayerRepeat.off) {
      await jumpTo(0);
    }
  }

  Future<void> previous() async {
    await _restored;
    final queue = state.queue;
    if (_player.position > _restartAfter || queue.before.isEmpty) {
      await seek(Duration.zero);
    } else {
      await jumpTo(queue.index - 1);
    }
  }

  /// Keeps playing, or stays paused.
  Future<void> jumpTo(int index) async {
    final queue = state.queue.at(index);
    if (queue.entries.isEmpty) return;
    if (_failedId != null) {
      await _load(queue);
      return;
    }
    _setCurrent(queue);
    await _command(() => _player.seek(Duration.zero, index: index));
    _reportedId = queue.current!.id;
    await _savePosition();
  }

  Future<void> setRepeat(PlayerRepeat repeat) async {
    await _restored;
    state = state.copyWith(repeat: repeat);
    await _commands.add(() => _player.setRepeat(repeat));
    await _saveQueue();
  }

  // Editing the queue

  Future<void> setShuffle({required bool on}) async {
    await _restored;
    await _replaceOthers(
      on
          ? state.queue.shuffle(ref.read(randomProvider))
          : state.queue.unshuffle(),
    );
  }

  Future<void> move(int from, int to) =>
      _replaceOthers(state.queue.move(from, to));

  Future<void> removeAt(int index) {
    final queue = state.queue.removeAt(index);
    return index == state.queue.index ? _load(queue) : _replaceOthers(queue);
  }

  /// What plays right now goes on: its file is already open.
  Future<void> relink(List<Move> moves) async {
    await _restored;
    final songs = {for (final m in moves) m.from.path: m.to};
    if (!state.queue.entries.any((e) => songs.containsKey(e.song.path))) return;
    final currentMoved = songs.containsKey(_song?.path);
    final queue = state.queue.updated(songs);
    await (currentMoved && !state.playing
        ? _load(queue, position: _player.position)
        : _replaceOthers(queue));
  }

  /// Leaves only the current song.
  Future<void> clearOthers() {
    final current = state.queue.current;
    return _replaceOthers(
      PlayQueue(
        entries: [?current],
        unshuffled: state.queue.isShuffled ? [?current?.id] : null,
      ),
    );
  }

  // Sleep timer

  void sleepIn(Duration time) {
    cancelSleep();
    _sleepTimer = Timer(time, () {
      cancelSleep();
      unawaited(pause());
    });
    state = state.copyWith(sleepAt: () => ref.read(clockProvider)().add(time));
  }

  void sleepAfterSong() {
    cancelSleep();
    state = state.copyWith(sleepAfterSong: true);
    _updateCrossfade();
  }

  void cancelSleep() {
    _sleepTimer?.cancel();
    state = state.copyWith(sleepAt: () => null, sleepAfterSong: false);
    _updateCrossfade();
  }

  // Talking to the player

  Future<void> _load(
    PlayQueue queue, {
    Duration position = Duration.zero,
    bool play = false,
  }) async {
    _failedId = null;
    _setCurrent(queue);
    // Otherwise it would count again each time the user comes back to it.
    if (_song case final song?) _counted = position >= _playedAfter(song);
    final entries = queue.entries;
    await _command(() async {
      if (entries.isEmpty) await _player.pause();
      try {
        await _player.load(
          [for (final e in entries) _item(e)],
          index: queue.index,
          position: position,
        );
        if (play) await _player.play();
      } on Object catch (e) {
        scheduleMicrotask(() => _onFailure(queue.current?.id, e, play: play));
      }
    });
    _reportedId = queue.current?.id;
    await _saveQueue();
    if (play || position == Duration.zero) await _savePosition();
  }

  Future<void> _replaceOthers(PlayQueue queue) async {
    state = state.copyWith(queue: queue);
    _updateCrossfade();
    _prioritizeMeasuring();
    final reported = _reportedId;
    _unsettled++;
    try {
      await _commands.add(
        () => _player.replaceOthers(
          before: [for (final e in queue.before) _item(e)],
          after: [for (final e in queue.after) _item(e)],
        ),
      );
    } finally {
      Timer(_settleTime, () {
        _unsettled--;
        // The song may have ended meanwhile.
        final now = _reportedId;
        if (ref.mounted && now != null && now != reported) _onCurrentId(now);
      });
    }
    await _saveQueue();
  }

  static PlayerItem _item(QueueEntry e) =>
      (id: e.id, uri: Uri.parse(e.song.uri));

  Future<void> _command(Future<void> Function() command) async {
    _unsettled++;
    try {
      await _commands.add(command);
    } finally {
      _unsettled--;
    }
  }

  void _setCurrent(PlayQueue queue) {
    _counted = false;
    _lastPosition = Duration.zero;
    state = state.copyWith(queue: queue);
    final album = _album;
    _albumInOrder = album != null && isAlbumInOrder(queue, album);
    _updateGain();
    _updateSound();
    _updateCrossfade();
    _prioritizeMeasuring();
  }

  void _onCurrentId(String id) {
    _reportedId = id;
    if (_unsettled > 0 || id == state.queue.current?.id) return;
    final index = state.queue.entries.indexWhere((e) => e.id == id);
    if (index < 0) return;
    _setCurrent(state.queue.at(index));
    if (state.sleepAfterSong) {
      cancelSleep();
      unawaited(pause());
    } else {
      unawaited(_savePosition());
    }
  }

  void _onPlaying(bool playing) {
    if (playing == state.playing) return;
    state = state.copyWith(playing: playing);
    if (!playing) {
      if (state.sleepAfterSong) cancelSleep();
      unawaited(_savePosition());
    }
  }

  void _onPosition(Duration position) {
    final song = _song;
    if (song == null || _unsettled > 0) return;
    // Repeating one song starts a new play without changing the song.
    if (position < _lastPosition && position < const Duration(seconds: 2)) {
      _counted = false;
      final end = song.duration - const Duration(seconds: 3);
      if (state.sleepAfterSong && _lastPosition >= end) {
        cancelSleep();
        unawaited(pause());
      }
    }
    _lastPosition = position;
    if (!state.playing) return;
    if (position > const Duration(seconds: 1) && state.failedTitle != null) {
      _failures = 0;
      state = state.copyWith(failedTitle: () => null);
    }
    if (!_counted && position >= _playedAfter(song)) {
      _counted = true;
      unawaited(
        ref
            .read(playHistoryProvider.notifier)
            .add(song.path)
            .catchError((Object e) => debugPrint('Play not recorded: $e')),
      );
    }
    if ((position - _savedPosition).abs() >= _positionInterval) {
      unawaited(_savePosition());
    }
  }

  static Duration _playedAfter(Song song) {
    final half = song.duration ~/ 2;
    return half < _countsAsPlayed ? half : _countsAsPlayed;
  }

  /// Goes on with the next song, but not forever: all songs may be gone, as
  /// when a memory card is taken out.
  void _onFailure(String? id, Object error, {bool play = false}) {
    if (!ref.mounted || id == null || id == _failedId) return;
    if (id != state.queue.current?.id) return;
    debugPrint('Playing failed: $error');
    final wasPlaying = play || state.playing;
    state = state.copyWith(failedTitle: () => _song!.title);
    _failures++;
    if (wasPlaying &&
        state.queue.after.isNotEmpty &&
        _failures < _maxFailures) {
      unawaited(_load(state.queue.at(state.queue.index + 1), play: true));
    } else {
      _failedId = id;
      unawaited(_commands.add(_player.pause));
    }
  }

  void _updateGain() {
    final song = _song;
    if (song == null) return;
    final settings = ref.read(settingsProvider).value ?? const Settings();
    final leveling = settings.levelVolume
        ? levelingGain(
            song,
            album: _levelsAlbum(settings) ? _album : null,
            loudness: ref.read(loudnessProvider).value ?? const LoudnessState(),
            targetLufs: settings.target.lufs,
          )
        : 0.0;
    // What the equalizer raises must not reach full scale.
    final gain = leveling - (_equalizer?.boost ?? 0);
    if (gain == _gain) return;
    _gain = gain;
    unawaited(
      _player
          .setGain(gain)
          .catchError((Object e) => debugPrint('Gain not set: $e')),
    );
  }

  void _updateCrossfade() {
    final settings = ref.read(settingsProvider).value ?? const Settings();
    final album = _album;
    // Albums have their own transitions, and "after this song" means its end.
    final overlaps =
        !state.sleepAfterSong &&
        !(album != null && goesOnWithAlbum(state.queue, album));
    _player.setCrossfade(overlaps ? settings.crossfade : Duration.zero);
  }

  void _updateSound() {
    final targets = soundTargets(
      state.queue.current,
      library: ref.read(libraryProvider).value,
      playlists: ref.read(playlistsProvider).value,
    );
    if (ref.read(equalizerProvider).value case final profiles?) {
      _setEqualizer(profiles.resolve(targets));
    }
    if (ref.read(soundProvider).value case final profiles?) {
      _setSound(profiles.resolve(targets));
    }
  }

  void _setEqualizer((SoundTarget, Equalizer) resolved) {
    final (target, equalizer) = resolved;
    if (equalizer != state.equalizer || target != state.equalizerTarget) {
      state = state.copyWith(equalizer: equalizer, equalizerTarget: target);
    }
    if (equalizer == _equalizer) return;
    _equalizer = equalizer;
    _updateGain();
    unawaited(
      _player
          .setEqualizer(equalizer.curve)
          .catchError((Object e) => debugPrint('Equalizer not set: $e')),
    );
  }

  void _setSound((SoundTarget, Sound) resolved) {
    final (target, sound) = resolved;
    if (sound != state.sound || target != state.soundTarget) {
      state = state.copyWith(sound: sound, soundTarget: target);
    }
    final before = _sound;
    _sound = sound;
    if (sound == before) return;
    unawaited(
      _commands
          .add(() async {
            if (sound.speed != before?.speed) {
              await _player.setSpeed(sound.speed);
            }
            if (sound.semitones != before?.semitones) {
              await _player.setPitch(sound.semitones.toDouble());
            }
          })
          .catchError((Object e) => debugPrint('Sound not set: $e')),
    );
  }

  List<Song>? get _album => switch ((_song, ref.read(libraryProvider).value)) {
    (final song?, final library?) => albumSongs(library, song),
    _ => null,
  };

  bool _levelsAlbum(Settings settings) => switch (settings.levelingUnit) {
    .song => false,
    .album => true,
    .auto => _albumInOrder,
  };

  void _prioritizeMeasuring() {
    final settings = ref.read(settingsProvider).value ?? const Settings();
    ref.read(loudnessProvider.notifier).prioritize([
      ?_song,
      if (_levelsAlbum(settings)) ...?_album,
      for (final e in state.queue.after.take(20)) e.song,
    ]);
  }

  // Going on where the user left off

  Future<void> _restore() async {
    // First of all: saving the queue drops what older versions kept there.
    for (final settings in [
      soundProvider.future,
      equalizerProvider.future,
      playlistsProvider.future,
    ]) {
      try {
        await ref.read(settings);
      } on Object catch (e) {
        debugPrint('Playing without own settings: $e');
      }
    }
    try {
      final store = await ref.read(documentStoreProvider.future);
      final raw = await store.read(_queueDocument);
      if (raw == null) return;
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final library = await ref.read(libraryProvider.future);
      final entries = <QueueEntry>[];
      for (final e in json['entries'] as List) {
        // Older versions did not save the playlist.
        final [id as String, path as String, ...more] = e as List;
        _lastId = max(_lastId, int.parse(id));
        if (library.byPath[path] case final song?) {
          entries.add((
            id: id,
            song: song,
            playlist: more.firstOrNull as String?,
          ));
        }
      }
      final rawPosition = await store.read(_positionDocument);
      final place = rawPosition == null
          ? const <String, dynamic>{}
          : jsonDecode(rawPosition) as Map<String, dynamic>;
      final index = entries.indexWhere((e) => e.id == place['id']);
      if (!ref.mounted) return;
      state = state.copyWith(
        repeat: PlayerRepeat.values.byName(json['repeat'] as String),
      );
      await _player.setRepeat(state.repeat);
      if (entries.isEmpty) return;
      _savedPosition = Duration(
        milliseconds: index < 0 ? 0 : place['ms'] as int,
      );
      await _load(
        PlayQueue(
          entries: entries,
          index: max(0, index),
          unshuffled: (json['unshuffled'] as List?)?.cast<String>(),
        ),
        position: _savedPosition,
      );
    } on Object catch (e) {
      // Only a convenience: the app is still useful with an empty queue.
      debugPrint('Restoring the queue failed: $e');
    }
  }

  Future<void> _saveQueue() => _write(
    _queueDocument,
    () => {
      'entries': [
        for (final e in state.queue.entries) [e.id, e.song.path, ?e.playlist],
      ],
      'unshuffled': state.queue.unshuffled,
      'repeat': state.repeat.name,
    },
  );

  /// For the playlist that the current song is from. Shuffled, the songs that
  /// follow are not the rest of the playlist, so the last place stays.
  Future<void> _rememberPlace() async {
    final current = state.queue.current;
    final playlist = current?.playlist;
    if (playlist == null ||
        state.queue.isShuffled ||
        _unsettled > 0 ||
        _failedId != null) {
      return;
    }
    try {
      await ref.read(placesProvider.notifier).remember(playlist, (
        path: current!.song.path,
        position: _player.position,
      ));
    } on Object catch (e) {
      debugPrint('Place in the playlist not saved: $e');
    }
  }

  Future<void> _savePosition() {
    unawaited(_rememberPlace());
    _savedPosition = _player.position;
    return _write(
      _positionDocument,
      () => {
        'id': state.queue.current?.id,
        'ms': _savedPosition.inMilliseconds,
      },
    );
  }

  Future<void> _write(String name, Object Function() content) =>
      _writes.add(() async {
        if (!ref.mounted) return;
        try {
          final store = await ref.read(documentStoreProvider.future);
          await store.write(name, jsonEncode(content()));
        } on Object catch (e) {
          debugPrint('Saving $name failed: $e');
        }
      });
}
