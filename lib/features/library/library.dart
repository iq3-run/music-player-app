import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:song_audio/song_audio.dart';

enum SongOrder {
  title('曲名順'),
  artist('アーティスト順'),
  added('追加した日が新しい順');

  new(this.label);
  final String label;
}

/// Songs that belong together, such as an album.
@immutable
class SongGroup {
  const new({
    required this.name,
    required this.songs,
    this.subtitle,
    this.fromAlbumTag = false,
  });

  final String name;
  final String? subtitle;

  /// Never empty.
  final List<Song> songs;

  /// False for artists and the like, and for loose songs that Android files
  /// as an album because they share a folder.
  bool get isAlbum => fromAlbumTag && songs.any((s) => s.isOnAlbum);
  final bool fromAlbumTag;
}

@immutable
class Library {
  new(Iterable<Song> songs, {this.allowed = true})
    : songs = _sorted(songs, (s) => [s.title]);

  /// By title.
  final List<Song> songs;

  /// False if the user has not let the app read the device's music.
  final bool allowed;

  late final Map<String, Song> byPath = {for (final s in songs) s.path: s};

  late final List<SongGroup> albums = _groups(
    (s) => s.album == null ? null : '${s.albumId}',
    name: (s) => s.album!,
    subtitle: (songs) {
      final artists = {for (final s in songs) ?s.artist};
      return artists.length > 1 ? 'いろいろなアーティスト' : artists.firstOrNull;
    },
    inside: (s) => [s.track ?? 0, s.title],
    fromAlbumTag: true,
  );

  late final List<SongGroup> artists = _groups(
    (s) => s.artist,
    name: (s) => s.artist!,
    subtitle: (songs) => '${songs.length}曲',
    inside: (s) => [s.album ?? '', s.track ?? 0, s.title],
  );

  /// Tags differ in case from one shop to the next.
  late final List<SongGroup> genres = _groups(
    (s) => s.genre == null ? null : plainText(s.genre!),
    name: (s) => s.genre!,
    subtitle: (songs) => '${songs.length}曲',
    inside: (s) => [s.artist ?? '\uffff', s.album ?? '', s.track ?? 0, s.title],
  );

  /// Only those with songs right inside, in the order of the files' names.
  late final List<SongGroup> folders = _groups(
    (s) => _folderOf(s.path),
    name: (s) => _readable(s.path).last,
    subtitle: (songs) => [
      if (_readable(songs.first.path) case [...final parents, _]
          when parents.isNotEmpty)
        parents.join('/'),
      '${songs.length}曲',
    ].join('・'),
    inside: (s) => [_numbersPadded(s.path)],
  );

  /// Those of [paths] that are on the device.
  List<Song> at(Iterable<String> paths) => [for (final p in paths) ?byPath[p]];

  List<Song> ordered(SongOrder order) => switch (order) {
    .title => songs,
    .artist => _sorted(songs, (s) => [s.artist ?? '\uffff', s.title]),
    .added => _sorted(songs, (s) => [-s.addedAt, s.title]),
  };

  SongGroup? albumOf(Song song) =>
      albums.where((a) => a.songs.any((s) => s.path == song.path)).firstOrNull;

  SongGroup? artistOf(Song song) =>
      artists.where((a) => a.name == song.artist).firstOrNull;

  /// Songs whose title, artist or album contains every word of [query].
  List<Song> search(String query) {
    final words = plainText(query).split(RegExp(r'\s+'))
      ..removeWhere((w) => w.isEmpty);
    if (words.isEmpty) return const [];
    return [
      for (final s in songs)
        if (plainText('${s.title}\n${s.artist ?? ''}\n${s.album ?? ''}')
            case final text when words.every(text.contains))
          s,
    ];
  }

  List<SongGroup> _groups(
    String? Function(Song) key, {
    required String Function(Song) name,
    required String? Function(List<Song>) subtitle,
    required List<Comparable<Object>> Function(Song) inside,
    bool fromAlbumTag = false,
  }) {
    final groups = <String, List<Song>>{};
    for (final s in songs) {
      if (key(s) case final k?) (groups[k] ??= []).add(s);
    }
    final byName = groups.entries.toList()
      ..sort((a, b) {
        final order = plainText(name(a.value.first))
            .compareTo(plainText(name(b.value.first)));
        return order != 0 ? order : a.key.compareTo(b.key);
      });
    return [
      for (final MapEntry(value: group) in byName)
        SongGroup(
          name: name(group.first),
          subtitle: subtitle(group),
          songs: _sorted(group, inside),
          fromAlbumTag: fromAlbumTag,
        ),
    ];
  }
}

String _folderOf(String path) =>
    path.substring(0, max(0, path.lastIndexOf('/')));

/// The folders down to the file at [path], with the storage it is on named as
/// people know it. Never empty.
List<String> _readable(String path) {
  final folder = _folderOf(path);
  final storage = RegExp(r'^/storage/(emulated/\d+|[^/]+)').firstMatch(folder);
  final parts = folder
      .substring(storage?.end ?? 0)
      .split('/')
      .where((p) => p.isNotEmpty);
  final isInternal = storage?[1]!.startsWith('emulated/') ?? true;
  return [
    if (!isInternal)
      'SDカード'
    else if (parts.isEmpty)
      if (storage == null) '/' else '内部ストレージ',
    ...parts,
  ];
}

/// Puts "2" before "10".
String _numbersPadded(String text) =>
    plainText(text)
        .replaceAllMapped(RegExp(r'\d+'), (m) => m[0]!.padLeft(12, '0'));

List<Song> _sorted(
  Iterable<Song> songs,
  List<Comparable<Object>> Function(Song) key,
) {
  final keyed = [
    for (final s in songs)
      (
        [
          for (final k in key(s))
            if (k is String) plainText(k) else k,
        ],
        s,
      ),
  ];
  int compare(
    (List<Comparable<Object>>, Song) a,
    (List<Comparable<Object>>, Song) b,
  ) {
    for (var i = 0; i < a.$1.length; i++) {
      final order = a.$1[i].compareTo(b.$1[i]);
      if (order != 0) return order;
    }
    return a.$2.path.compareTo(b.$2.path);
  }

  return [for (final (_, s) in keyed..sort(compare)) s];
}

/// Ignores what people don't type the same way: case, full-width letters, and
/// hiragana against katakana.
String plainText(String text) => String.fromCharCodes([
  for (final c in text.toLowerCase().runes)
    if (c == 0x3000)
      0x20
    else if (c >= 0xff01 && c <= 0xff5e)
      c - 0xfee0
    else if (c >= 0x30a1 && c <= 0x30f6)
      c - 0x60
    else
      c,
]).toLowerCase();
