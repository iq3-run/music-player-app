import 'dart:convert';
import 'dart:typed_data';

import 'package:music_player/features/library/library.dart';
import 'package:song_audio/song_audio.dart';

/// Reads and writes playlists as extended M3U, which most players know.
Uint8List encodeM3u(List<Song> songs) => utf8.encode(
  [
    '#EXTM3U',
    for (final s in songs) ...[
      '#EXTINF:${s.duration.inSeconds},${_line(_label(s))}',
      s.path,
    ],
    '',
  ].join('\n'),
);

String _label(Song s) =>
    s.artist == null ? s.title : '${s.artist} - ${s.title}';

String _line(String text) => text.replaceAll(RegExp(r'[\r\n]+'), ' ');

typedef M3uResult = ({List<Song> songs, List<String> missing});

/// Finds the songs of a playlist file on this device. The paths may come from
/// another device or a PC, so it also compares the end of the path, and then
/// the artist and title.
M3uResult decodeM3u(Uint8List bytes, Library library) {
  final byFileName = <String, List<Song>>{};
  final byLabel = <String, Song>{};
  for (final s in library.songs) {
    (byFileName[_parts(s.path).last] ??= []).add(s);
    byLabel['${s.artist ?? ''} - ${s.title}'.toLowerCase()] = s;
    if (s.artist == null) byLabel[s.title.toLowerCase()] = s;
  }

  final songs = <Song>[];
  final missing = <String>[];
  String? label;
  for (final raw in const LineSplitter().convert(_text(bytes))) {
    final line = raw.trim();
    if (line.startsWith('#EXTINF:')) {
      label = line.substring(line.indexOf(',') + 1).trim();
    }
    if (line.isEmpty || line.startsWith('#')) continue;
    final song =
        library.byPath[line] ??
        _closest(byFileName, _parts(_decoded(line))) ??
        byLabel[label?.toLowerCase()];
    if (song == null) {
      missing.add(label ?? _parts(_decoded(line)).last);
    } else {
      songs.add(song);
    }
    label = null;
  }
  return (songs: songs, missing: missing);
}

String _text(Uint8List bytes) {
  final text = utf8.decode(bytes, allowMalformed: true);
  return text.startsWith('\uFEFF') ? text.substring(1) : text;
}

String _decoded(String line) {
  if (!line.startsWith('file:')) return line;
  return Uri.tryParse(line)?.pathSegments.join('/') ?? line;
}

List<String> _parts(String path) => path.toLowerCase().split(RegExp(r'[/\\]'));

/// The song sharing the most folders with [parts], counted from the end.
/// Null if several do: a wrong song is worse than a missing one.
Song? _closest(Map<String, List<Song>> byFileName, List<String> parts) {
  final candidates = byFileName[parts.lastOrNull] ?? const [];
  var best = 0;
  Song? found;
  for (final s in candidates) {
    final own = _parts(s.path);
    var shared = 0;
    while (shared < own.length &&
        shared < parts.length &&
        own[own.length - 1 - shared] == parts[parts.length - 1 - shared]) {
      shared++;
    }
    if (shared > best) {
      best = shared;
      found = s;
    } else if (shared == best) {
      found = null;
    }
  }
  return found;
}
