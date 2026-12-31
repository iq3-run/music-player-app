import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:music_player/features/library/library_controller.dart';
import 'package:music_player/features/playback/play_history.dart';
import 'package:music_player/features/playlists/playlist.dart';
import 'package:music_player/features/playlists/playlists_controller.dart';
import 'package:song_audio/song_audio.dart';

const _maxResults = 50;

/// Songs heard within this time of each other belong to one session.
const _session = Duration(minutes: 20);

/// Songs from [library] that go with [seeds], the best match first.
///
/// Works offline, from the tags and from what the user put or played
/// together. Songs that match only by release year don't count.
List<Song> similarSongs(
  List<Song> seeds, {
  required List<Song> library,
  Playlists playlists = const Playlists(),
  PlayHistory history = const PlayHistory(),
}) {
  final seedPaths = {for (final s in seeds) s.path};
  final artists = _weights(seeds.map((s) => s.artist));
  final albums = _weights(seeds.map((s) => s.album == null ? null : s.albumId));
  final genres = _weights(seeds.map((s) => s.genre));
  final years = [for (final s in seeds) ?s.year];

  final together = <String, double>{};
  void addTogether(Iterable<String> paths, double weight) {
    for (final path in paths) {
      together[path] = (together[path] ?? 0) + weight;
    }
  }

  for (final list in [
    playlists.favorites,
    for (final p in playlists.all) p.paths,
  ]) {
    final members = list.toSet();
    final shared = members.intersection(seedPaths).length;
    // A list with everything in it says little about any song.
    if (shared > 0) addTogether(members, 4 / sqrt(members.length));
  }
  final plays = history.plays;
  for (var i = 1; i < plays.length; i++) {
    final (a, b) = (plays[i - 1], plays[i]);
    if (b.at.difference(a.at) > _session) continue;
    if (seedPaths.contains(a.path)) addTogether([b.path], 0.5);
    if (seedPaths.contains(b.path)) addTogether([a.path], 0.5);
  }

  final scored = <(double, Song)>[];
  for (final s in library) {
    if (seedPaths.contains(s.path)) continue;
    var score =
        3.0 * (artists[s.artist] ?? 0) +
        (albums[s.albumId] ?? 0) +
        2 * (genres[s.genre] ?? 0) +
        min(3.0, together[s.path] ?? 0);
    if (score == 0) continue;
    if (s.year case final year? when years.any((y) => (y - year).abs() <= 3)) {
      score += 0.5;
    }
    scored.add((score, s));
  }
  scored.sort((a, b) {
    final byScore = b.$1.compareTo(a.$1);
    return byScore != 0 ? byScore : a.$2.title.compareTo(b.$2.title);
  });
  return [for (final (_, s) in scored.take(_maxResults)) s];
}

/// How common each tag is, from 0 to 1 for the most common.
Map<Object, double> _weights(Iterable<Object?> tags) {
  final counts = <Object, int>{};
  for (final tag in tags) {
    if (tag != null) counts[tag] = (counts[tag] ?? 0) + 1;
  }
  final most = counts.values.fold(1, max);
  return counts.map((tag, count) => MapEntry(tag, count / most));
}

/// Finds songs that go with the given ones, using everything the app knows.
final similarSongsFinderProvider = Provider<List<Song> Function(List<Song>)>((
  ref,
) {
  final library = ref.watch(libraryProvider).value?.songs ?? const [];
  final playlists = ref.watch(playlistsProvider).value ?? const Playlists();
  final history = ref.watch(playHistoryProvider).value ?? const PlayHistory();
  return (seeds) => similarSongs(
    seeds,
    library: library,
    playlists: playlists,
    history: history,
  );
});
