import 'package:flutter/foundation.dart';
import 'package:music_player/features/library/library.dart';
import 'package:music_player/features/loudness/leveling.dart';
import 'package:music_player/features/moved_songs/moves.dart';
import 'package:music_player/features/playback/play_queue.dart';
import 'package:music_player/features/playlists/playlist.dart';

/// How songs are played.
@immutable
class Sound {
  const new({this.speed = 1, this.semitones = 0});

  factory fromJson(Map<String, dynamic> json) => Sound(
    speed: (json['speed'] as num).toDouble(),
    semitones: json['semitones'] as int,
  );

  final double speed;
  final int semitones;

  Sound copyWith({double? speed, int? semitones}) =>
      Sound(speed: speed ?? this.speed, semitones: semitones ?? this.semitones);

  Map<String, Object?> toJson() => {'speed': speed, 'semitones': semitones};

  @override
  bool operator ==(Object other) =>
      other is Sound && other.speed == speed && other.semitones == semitones;

  @override
  int get hashCode => Object.hash(speed, semitones);
}

/// What a [Sound] is for.
@immutable
sealed class SoundTarget {
  const new(this.label);

  final String label;
}

class SongTarget extends SoundTarget {
  const new(this.path) : super('この曲');
  final String path;

  @override
  bool operator ==(Object other) => other is SongTarget && other.path == path;

  @override
  int get hashCode => path.hashCode;
}

class PlaylistTarget extends SoundTarget {
  const new(this.id) : super('プレイリスト');
  final String id;

  @override
  bool operator ==(Object other) => other is PlaylistTarget && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// Known by its songs: Android's own IDs for albums don't last.
class AlbumTarget extends SoundTarget {
  const new(this.paths) : super('アルバム');
  final List<String> paths;

  @override
  bool operator ==(Object other) =>
      other is AlbumTarget && listEquals(other.paths, paths);

  @override
  int get hashCode => Object.hashAll(paths);
}

class GeneralTarget extends SoundTarget {
  const new() : super('全体');
}

/// Everything that a song at some place in the queue takes its sound from,
/// the most specific first.
List<SoundTarget> soundTargets(
  QueueEntry? entry, {
  Library? library,
  Playlists? playlists,
}) => [
  if (entry != null) ...[
    SongTarget(entry.song.path),
    if (entry.playlist case final id? when playlists?.find(id) != null)
      PlaylistTarget(id),
    if (library != null)
      if (albumSongs(library, entry.song) case final album?)
        AlbumTarget([for (final s in album) s.path]),
  ],
  const GeneralTarget(),
];

typedef AlbumSound = ({Set<String> paths, Sound sound});

@immutable
class SoundProfiles {
  const new({
    this.general = const Sound(),
    this.songs = const {},
    this.playlists = const {},
    this.albums = const [],
  });

  factory fromJson(Map<String, dynamic> json) => SoundProfiles(
    general: Sound.fromJson(json['general'] as Map<String, dynamic>),
    songs: _sounds(json['songs']),
    playlists: _sounds(json['playlists']),
    albums: [
      for (final a in json['albums'] as List)
        if (a case final Map<String, dynamic> album)
          (
            paths: {...(album['paths'] as List).cast<String>()},
            sound: Sound.fromJson(album),
          ),
    ],
  );

  final Sound general;

  /// By path.
  final Map<String, Sound> songs;

  /// By id.
  final Map<String, Sound> playlists;
  final List<AlbumSound> albums;

  /// The songs that have to be found again if they move.
  Iterable<String> get paths => [
    ...songs.keys,
    for (final a in albums) ...a.paths,
  ];

  /// Null if [target] has no sound of its own.
  Sound? of(SoundTarget target) => switch (target) {
    SongTarget(:final path) => songs[path],
    PlaylistTarget(:final id) => playlists[id],
    // Songs may have been added to the album since.
    AlbumTarget(:final paths) =>
      albums.where((a) => paths.any(a.paths.contains)).firstOrNull?.sound,
    GeneralTarget() => general,
  };

  /// The first of [targets] with a sound of its own; they are never mixed.
  (SoundTarget, Sound) resolve(Iterable<SoundTarget> targets) {
    for (final target in targets) {
      if (of(target) case final sound?) return (target, sound);
    }
    return (const GeneralTarget(), general);
  }

  /// With null, [target] goes back to what the others say.
  SoundProfiles put(SoundTarget target, Sound? sound) => switch (target) {
    SongTarget(:final path) => _copy(songs: _put(songs, path, sound)),
    PlaylistTarget(:final id) => _copy(playlists: _put(playlists, id, sound)),
    AlbumTarget(:final paths) => _copy(
      albums: [
        for (final a in albums)
          if (!paths.any(a.paths.contains)) a,
        if (sound != null) (paths: paths.toSet(), sound: sound),
      ],
    ),
    GeneralTarget() => _copy(general: sound ?? const Sound()),
  };

  /// The user can link a song to one that was there all along. What is set
  /// for that one, or for its album, stays.
  SoundProfiles relinked(List<Move> moves) {
    final to = {for (final m in moves) m.from.path: m.to.path};
    final relinked = {
      for (final e in songs.entries)
        if (!to.containsKey(e.key)) e.key: e.value,
    };
    for (final MapEntry(key: path, value: sound) in songs.entries) {
      if (to[path] case final path?) relinked.putIfAbsent(path, () => sound);
    }
    final taken = {
      for (final a in albums) ...a.paths.where((p) => !to.containsKey(p)),
    };
    return _copy(
      songs: relinked,
      albums: [
        for (final a in albums)
          if ({
                for (final p in a.paths)
                  if (to[p] case final path?) ...[
                    if (taken.add(path)) path,
                  ] else
                    p,
              }
              case final paths when paths.isNotEmpty)
            (paths: paths, sound: a.sound),
      ],
    );
  }

  SoundProfiles _copy({
    Sound? general,
    Map<String, Sound>? songs,
    Map<String, Sound>? playlists,
    List<AlbumSound>? albums,
  }) => SoundProfiles(
    general: general ?? this.general,
    songs: songs ?? this.songs,
    playlists: playlists ?? this.playlists,
    albums: albums ?? this.albums,
  );

  Map<String, Object?> toJson() => {
    'general': general.toJson(),
    'songs': {for (final e in songs.entries) e.key: e.value.toJson()},
    'playlists': {for (final e in playlists.entries) e.key: e.value.toJson()},
    'albums': [
      for (final a in albums) {'paths': a.paths.toList(), ...a.sound.toJson()},
    ],
  };

  static Map<String, Sound> _sounds(Object? json) => {
    for (final MapEntry(:key, :value)
        in (json! as Map<String, dynamic>).entries)
      key: Sound.fromJson(value as Map<String, dynamic>),
  };

  static Map<String, Sound> _put(
    Map<String, Sound> old,
    String key,
    Sound? sound,
  ) {
    final map = {...old}..remove(key);
    return sound == null ? map : {...map, key: sound};
  }
}
