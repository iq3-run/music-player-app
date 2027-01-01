import 'package:song_audio/song_audio.dart';

/// A song whose file was moved or renamed.
typedef Move = ({Song from, Song to});

/// Finds out where [missing] songs went. Only looks at [added], the songs
/// that just appeared, and leaves out whatever is not certain: a wrong song
/// in a playlist is worse than a missing one. No two songs end up as one.
List<Move> findMoves(List<Song> missing, List<Song> added) {
  final byLength = _byLength(added);
  final moves = [
    for (final from in missing)
      if (_closest(from, [
            for (final to in _around(byLength, from))
              if (_isSameFile(from, to)) to,
          ])
          case final to?)
        (from: from, to: to),
  ];
  final claims = <String, List<Song>>{};
  for (final m in moves) {
    (claims[m.to.path] ??= []).add(m.from);
  }
  return [
    for (final m in moves)
      if (_closest(m.to, claims[m.to.path]!)?.path == m.from.path) m,
  ];
}

/// Songs that could be each of the [missing] ones, for the user to choose
/// from. Leaves out those that resemble nothing.
List<({Song missing, List<Song> candidates})> findCandidates(
  Iterable<Song> missing,
  List<Song> songs,
) {
  final byLength = _byLength(songs);
  return [
    for (final from in missing)
      if ([
            for (final to in _around(byLength, from))
              if (_isAlike(from, to)) to,
          ]
          case final candidates when candidates.isNotEmpty)
        (missing: from, candidates: candidates),
  ];
}

Map<int, List<Song>> _byLength(List<Song> songs) {
  final map = <int, List<Song>>{};
  for (final s in songs) {
    (map[s.duration.inSeconds] ??= []).add(s);
  }
  return map;
}

Iterable<Song> _around(Map<int, List<Song>> byLength, Song song) => [
  for (var i = -1; i <= 1; i++) ...?byLength[song.duration.inSeconds + i],
];

/// The same tags and about the same length.
bool _isAlike(Song a, Song b) =>
    a.artist == b.artist &&
    (a.album == b.album || (a.isAlbumFromFolder && b.isAlbumFromFolder)) &&
    (a.title == b.title ||
        // Without a title tag, renaming the file changes the title.
        (a.isTitleFromFile && b.isTitleFromFile && _isSameSize(a, b))) &&
    (a.duration - b.duration).abs() <= const Duration(seconds: 1);

bool _isSameFile(Song a, Song b) =>
    _isAlike(a, b) &&
    // Scans by older versions of the app don't tell the size. If it is the
    // same, versions of Android may still disagree a little on the length.
    (a.size == 0 || b.size == 0
        ? a.duration == b.duration
        : a.size == b.size) &&
    // Recordings of a fixed length can have the same size by chance.
    (a.title == b.title || a.modifiedAt == b.modifiedAt);

bool _isSameSize(Song a, Song b) => a.size != 0 && a.size == b.size;

/// Of several copies, the one whose path ends most like before. Null if that
/// doesn't decide it.
Song? _closest(Song from, List<Song> copies) {
  if (copies.length < 2) return copies.firstOrNull;
  final parts = from.path.split('/').reversed.toList();
  var best = -1;
  Song? found;
  for (final copy in copies) {
    final own = copy.path.split('/').reversed.toList();
    var shared = 0;
    while (shared < own.length &&
        shared < parts.length &&
        own[shared] == parts[shared]) {
      shared++;
    }
    if (shared > best) {
      best = shared;
      found = copy;
    } else if (shared == best) {
      found = null;
    }
  }
  return found;
}
