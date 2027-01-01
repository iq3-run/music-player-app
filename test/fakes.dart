import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:app_kit/app_kit.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:music_player/features/library/library_controller.dart';
import 'package:music_player/features/playback/playback_controller.dart';
import 'package:music_player/features/playlists/playlist_files.dart';
import 'package:song_audio/song_audio.dart';

Song song(
  String title, {
  String? artist,
  String? album,
  int? albumId,
  String? genre,
  int? track,
  int? year,
  int addedAt = 0,
  int modifiedAt = 1,
  int size = 0,
  String folder = '/music',
  Duration duration = const Duration(minutes: 4),
}) => Song(
  path: '$folder/$title.mp3',
  uri: 'content://songs/$title',
  title: title,
  artist: artist,
  album: album,
  albumId: albumId,
  genre: genre,
  track: track,
  year: year,
  addedAt: addedAt,
  modifiedAt: modifiedAt,
  size: size,
  duration: duration,
);

class FakeDevice implements DeviceMusic {
  new([this.songs = const []]);

  List<Song> songs;
  bool allowed = true;
  bool allowsWhenAsked = true;
  Map<String, Loudness> loudness = {};
  final List<String> measured = [];

  /// By title.
  Map<String, String> songLyrics = {};

  /// Those that show up once the user has chosen a folder.
  Map<String, String> lyricsInFolder = {};
  double currentVolume = 0.5;

  @override
  Future<bool> hasPermission() async => allowed;

  @override
  Future<bool> requestPermission() async =>
      allowed = allowed || allowsWhenAsked;

  @override
  Future<List<Song>> scan() async => songs;

  @override
  Future<Uri?> artwork(Song song) async => null;

  bool artworkShared = false;

  @override
  Future<void> shareArtwork({required bool allowed}) async =>
      artworkShared = allowed;

  @override
  Future<String?> lyrics(Song song) async => songLyrics[song.title];

  @override
  Future<bool> chooseLyricsFolder() async {
    songLyrics.addAll(lyricsInFolder);
    return true;
  }

  @override
  Future<Loudness> measureLoudness(Song song) async {
    measured.add(song.title);
    return loudness[song.title] ?? (throw Exception('broken file'));
  }

  @override
  Future<double> volume() async => currentVolume;

  @override
  Future<void> setVolume(double volume) async => currentVolume = volume;
}

/// Behaves like the real player, but time only passes through [advance].
class FakePlayer implements SongPlayer {
  final _ids = StreamController<String>.broadcast(sync: true);
  final _playing = StreamController<bool>.broadcast(sync: true);
  final _positions = StreamController<Duration>.broadcast(sync: true);
  final _errors = StreamController<Object>.broadcast(sync: true);

  List<PlayerItem> items = [];
  int index = 0;
  bool isPlaying = false;
  double gain = 0;
  double speed = 1;
  double semitones = 0;
  Map<double, double>? curve;
  int loads = 0;
  PlayerRepeat repeat = PlayerRepeat.off;
  Set<String> broken = {};

  List<String> get titles => [for (final i in items) _title(i)];
  String get title => _title(items[index]);

  static String _title(PlayerItem item) => item.uri.pathSegments.last;

  @override
  Duration position = Duration.zero;

  void advance(Duration time) {
    position += time;
    _positions.add(position);
  }

  /// The current song ends.
  void finish() {
    if (repeat == PlayerRepeat.one) {
      position = Duration.zero;
    } else if (index + 1 < items.length) {
      index++;
      position = Duration.zero;
      _ids.add(items[index].id);
    } else {
      isPlaying = false;
      _playing.add(false);
    }
    _positions.add(position);
  }

  @override
  Future<Duration?> load(
    List<PlayerItem> items, {
    int index = 0,
    Duration position = Duration.zero,
  }) async {
    loads++;
    this.items = [...items];
    this.index = index;
    this.position = position;
    if (items.isEmpty) return null;
    _ids.add(items[index].id);
    if (broken.contains(title)) throw Exception('cannot play');
    _positions.add(position);
    return null;
  }

  @override
  Future<void> replaceOthers({
    required List<PlayerItem> before,
    required List<PlayerItem> after,
  }) async {
    final current = items[index];
    items = [...before, current, ...after];
    index = before.length;
  }

  @override
  Future<void> play() async {
    isPlaying = true;
    _playing.add(true);
  }

  @override
  Future<void> pause() async {
    isPlaying = false;
    _playing.add(false);
  }

  @override
  Future<void> seek(Duration position, {int? index}) async {
    if (index != null) {
      this.index = index;
      _ids.add(items[index].id);
    }
    this.position = position;
    _positions.add(position);
  }

  @override
  Future<void> setRepeat(PlayerRepeat repeat) async => this.repeat = repeat;

  Duration crossfade = Duration.zero;

  @override
  void setCrossfade(Duration length) => crossfade = length;

  @override
  Future<void> setSpeed(double speed) async => this.speed = speed;

  @override
  Future<void> setPitch(double semitones) async => this.semitones = semitones;

  @override
  Future<void> setGain(double db) async => gain = db;

  @override
  Future<void> setEqualizer(Map<double, double>? curve) async =>
      this.curve = curve;

  @override
  Stream<Duration> get positions => _positions.stream;

  @override
  Stream<String> get currentIds => _ids.stream;

  @override
  Stream<bool> get playing => _playing.stream;

  @override
  Stream<Object> get errors => _errors.stream;

  @override
  Future<void> dispose() async {}
}

class FakeFiles implements PlaylistFiles {
  PickedFile? picked;
  final Map<String, Uint8List> saved = {};

  @override
  Future<PickedFile?> pick() async => picked;

  @override
  Future<bool> save(String name, Uint8List bytes) async {
    saved[name] = bytes;
    return true;
  }
}

List<Override> testOverrides({
  required FakeDevice device,
  required FakePlayer player,
  required MemoryDocumentStore store,
  FakeFiles? files,
}) => [
  documentStoreProvider.overrideWith((ref) async => store),
  deviceMusicProvider.overrideWithValue(device),
  songPlayerProvider.overrideWithValue(player),
  randomProvider.overrideWithValue(Random(2)),
  clockProvider.overrideWithValue(() => DateTime(2027, 1, 5, 21)),
  playlistFilesProvider.overrideWithValue(files ?? FakeFiles()),
];
