import 'package:flutter/foundation.dart';
import 'package:song_audio/song_audio.dart';

enum SongOrder {
  title('曲名順'),
  artist('アーティスト順'),
  added('追加した日が新しい順');

  new(this.label);
  final String label;
}

/// Songs that belong together: an album, or an artist's songs.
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

  /// False for an artist, and for loose songs that Android files as an album
  /// because they share a folder.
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
    final words = _plain(query).split(RegExp(r'\s+'))
      ..removeWhere((w) => w.isEmpty);
    if (words.isEmpty) return const [];
    return [
      for (final s in songs)
        if (_plain('${s.title}\n${s.artist ?? ''}\n${s.album ?? ''}')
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
    return [
      for (final group in groups.values)
        SongGroup(
          name: name(group.first),
          subtitle: subtitle(group),
          songs: _sorted(group, inside),
          fromAlbumTag: fromAlbumTag,
        ),
    ]..sort((a, b) => _plain(a.name).compareTo(_plain(b.name)));
  }
}

List<Song> _sorted(
  Iterable<Song> songs,
  List<Comparable<Object>> Function(Song) key,
) {
  final keyed = [
    for (final s in songs)
      (
        [
          for (final k in key(s))
            if (k is String) _plain(k) else k,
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
String _plain(String text) => String.fromCharCodes([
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
