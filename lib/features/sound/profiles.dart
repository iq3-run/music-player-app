import 'package:flutter/foundation.dart';
import 'package:music_player/features/library/library.dart';
import 'package:music_player/features/loudness/leveling.dart';
import 'package:music_player/features/moved_songs/moves.dart';
import 'package:music_player/features/playback/play_queue.dart';
import 'package:music_player/features/playlists/playlist.dart';

/// What a setting is for.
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

/// Everything that a song at some place in the queue takes its settings from,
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

typedef AlbumSetting<T> = ({Set<String> paths, T value});

/// Settings of one kind: one for everything, and others for single songs,
/// playlists and albums.
@immutable
class Profiles<T> {
  const new({
    required this.general,
    this.songs = const {},
    this.playlists = const {},
    this.albums = const [],
  });

  factory fromJson(
    Map<String, dynamic> json,
    T Function(Map<String, dynamic>) decode,
  ) {
    Map<String, T> all(Object? json) => {
      for (final MapEntry(:key, :value)
          in (json! as Map<String, dynamic>).entries)
        key: decode(value as Map<String, dynamic>),
    };
    return Profiles(
      general: decode(json['general'] as Map<String, dynamic>),
      songs: all(json['songs']),
      playlists: all(json['playlists']),
      albums: [
        for (final a in json['albums'] as List)
          if (a case final Map<String, dynamic> album)
            (
              paths: {...(album['paths'] as List).cast<String>()},
              value: decode(album),
            ),
      ],
    );
  }

  final T general;

  /// By path.
  final Map<String, T> songs;

  /// By id.
  final Map<String, T> playlists;
  final List<AlbumSetting<T>> albums;

  /// The songs that have to be found again if they move.
  Iterable<String> get paths => [
    ...songs.keys,
    for (final a in albums) ...a.paths,
  ];

  /// Null if [target] has no setting of its own.
  T? of(SoundTarget target) => switch (target) {
    SongTarget(:final path) => songs[path],
    PlaylistTarget(:final id) => playlists[id],
    // Songs may have been added to the album since.
    AlbumTarget(:final paths) =>
      albums.where((a) => paths.any(a.paths.contains)).firstOrNull?.value,
    GeneralTarget() => general,
  };

  /// The first of [targets] with a setting of its own; they are never mixed.
  (SoundTarget, T) resolve(Iterable<SoundTarget> targets) {
    for (final target in targets) {
      if (of(target) case final value?) return (target, value);
    }
    return (const GeneralTarget(), general);
  }

  /// With null, [target] goes back to what the others say.
  Profiles<T> put(SoundTarget target, T? value) => switch (target) {
    SongTarget(:final path) => _copy(songs: _put(songs, path, value)),
    PlaylistTarget(:final id) => _copy(playlists: _put(playlists, id, value)),
    AlbumTarget(:final paths) => _copy(
      albums: [
        for (final a in albums)
          if (!paths.any(a.paths.contains)) a,
        if (value != null) (paths: paths.toSet(), value: value),
      ],
    ),
    GeneralTarget() => _copy(general: value ?? general),
  };

  /// The user can link a song to one that was there all along. What is set
  /// for that one, or for its album, stays.
  Profiles<T> relinked(List<Move> moves) {
    final to = {for (final m in moves) m.from.path: m.to.path};
    final relinked = {
      for (final e in songs.entries)
        if (!to.containsKey(e.key)) e.key: e.value,
    };
    for (final MapEntry(key: path, :value) in songs.entries) {
      if (to[path] case final path?) relinked.putIfAbsent(path, () => value);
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
            (paths: paths, value: a.value),
      ],
    );
  }

  Profiles<T> _copy({
    T? general,
    Map<String, T>? songs,
    Map<String, T>? playlists,
    List<AlbumSetting<T>>? albums,
  }) => Profiles<T>(
    general: general ?? this.general,
    songs: songs ?? this.songs,
    playlists: playlists ?? this.playlists,
    albums: albums ?? this.albums,
  );

  Map<String, Object?> toJson(Map<String, Object?> Function(T) encode) => {
    'general': encode(general),
    'songs': {for (final e in songs.entries) e.key: encode(e.value)},
    'playlists': {for (final e in playlists.entries) e.key: encode(e.value)},
    'albums': [
      for (final a in albums) {'paths': a.paths.toList(), ...encode(a.value)},
    ],
  };

  static Map<String, T> _put<T>(Map<String, T> old, String key, T? value) {
    final map = {...old}..remove(key);
    return value == null ? map : {...map, key: value};
  }
}
