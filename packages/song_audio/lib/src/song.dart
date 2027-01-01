import 'package:meta/meta.dart';

/// A song on the device, as Android's media library describes it.
@immutable
class Song {
  const new({
    required this.path,
    required this.uri,
    required this.title,
    required this.duration,
    this.artist,
    this.album,
    this.albumId,
    this.genre,
    this.track,
    this.year,
    this.addedAt = 0,
    this.modifiedAt = 0,
    this.size = 0,
  });

  factory fromJson(Map<String, dynamic> json) => Song(
    path: json['path'] as String,
    uri: json['uri'] as String,
    title: _known(json['title']) ?? _fileName(json['path'] as String),
    duration: Duration(milliseconds: (json['durationMs'] ?? 0) as int),
    artist: _known(json['artist']),
    album: _known(json['album']),
    albumId: json['albumId'] as int?,
    genre: _known(json['genre']),
    track: _positive(json['track']),
    year: _positive(json['year']),
    addedAt: (json['addedAt'] ?? 0) as int,
    modifiedAt: (json['modifiedAt'] ?? 0) as int,
    size: (json['size'] ?? 0) as int,
  );

  /// Identifies the song. Unlike Android's own IDs, it survives the media
  /// library being rebuilt.
  final String path;

  /// Where to play it from.
  final String uri;
  final String title;
  final Duration duration;

  /// Null, like the other tags, if the file doesn't tell.
  final String? artist;
  final String? album;
  final int? albumId;
  final String? genre;
  final int? track;
  final int? year;

  /// Seconds since the epoch.
  final int addedAt;
  final int modifiedAt;

  /// Of the file, in bytes; 0 if unknown.
  final int size;

  /// Whether the title is only the file's name, for lack of a tag. Also true
  /// if the tag happens to say the same.
  bool get isTitleFromFile => title == _fileName(path);

  /// Android files songs without an album tag under their folder's name.
  bool get isAlbumFromFolder => album != null && album == _folder;

  /// Whether the album tag can be trusted. It can name the folder by chance,
  /// but then the song usually has a number.
  bool get isOnAlbum =>
      albumId != null && album != null && (!isAlbumFromFolder || track != null);

  /// Songs with the same key share one cover picture. Songs that only share
  /// a folder have nothing to do with each other.
  String get artworkKey =>
      albumId != null && album != null && !isAlbumFromFolder
      ? 'album-$albumId'
      : 'song-${Uri.parse(uri).pathSegments.lastOrNull}';

  /// Where other apps, such as Android Auto, find the cover picture, if they
  /// may. There is nothing behind it if the song has none.
  Uri get sharedArtwork =>
      Uri.parse('content://com.iq3run.song_audio.artwork/$artworkKey');

  String? get _folder {
    final parts = path.split('/');
    return parts.length < 2 ? null : parts[parts.length - 2];
  }

  Map<String, Object?> toJson() => {
    'path': path,
    'uri': uri,
    'title': title,
    'durationMs': duration.inMilliseconds,
    'artist': ?artist,
    'album': ?album,
    'albumId': ?albumId,
    'genre': ?genre,
    'track': ?track,
    'year': ?year,
    'addedAt': addedAt,
    'modifiedAt': modifiedAt,
    if (size != 0) 'size': size,
  };

  static String? _known(Object? tag) {
    final text = (tag as String?)?.trim();
    return text == null || text.isEmpty || text == '<unknown>' ? null : text;
  }

  static int? _positive(Object? n) => n is int && n > 0 ? n : null;

  static String _fileName(String path) =>
      path.split('/').last.replaceFirst(RegExp(r'\.[^.]+$'), '');
}
