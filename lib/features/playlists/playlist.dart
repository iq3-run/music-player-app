import 'package:flutter/foundation.dart';

@immutable
class Playlist {
  const new({required this.id, required this.name, this.paths = const []});

  factory fromJson(Map<String, dynamic> json) => Playlist(
    id: json['id'] as String,
    name: json['name'] as String,
    paths: (json['paths'] as List).cast<String>(),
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

  /// By the time they were made.
  final List<Playlist> all;

  /// Paths, the latest first.
  final List<String> favorites;

  Playlist? find(String id) => all.where((p) => p.id == id).firstOrNull;
}
