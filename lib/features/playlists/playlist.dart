import 'package:flutter/foundation.dart';

@immutable
class Playlist {
  const new({required this.id, required this.name, this.paths = const []});

  factory fromJson(Map<String, dynamic> json) => Playlist(
    id: json['id'] as String,
    name: json['name'] as String,
    // Copied, so that a wrong type shows at once.
    paths: (json['paths'] as List).cast<String>().toList(),
  );

  final String id;
  final String name;

  /// In playing order. Songs missing from the device are kept, in case the
  /// memory card comes back.
  final List<String> paths;

  Playlist copyWith({String? name, List<String>? paths}) =>
      Playlist(id: id, name: name ?? this.name, paths: paths ?? this.paths);

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'paths': paths};
}

@immutable
class Playlists {
  const new({this.all = const [], this.favorites = const []});

  factory fromJson(Map<String, dynamic> json) => Playlists(
    all: [
      for (final p in json['playlists'] as List)
        Playlist.fromJson(p as Map<String, dynamic>),
    ],
    favorites: (json['favorites'] as List).cast<String>().toList(),
  );

  /// By the time they were made.
  final List<Playlist> all;

  /// Paths, the latest first.
  final List<String> favorites;

  Map<String, Object?> toJson() => {
    'playlists': [for (final p in all) p.toJson()],
    'favorites': favorites,
  };

  Playlist? find(String id) => all.where((p) => p.id == id).firstOrNull;
}
