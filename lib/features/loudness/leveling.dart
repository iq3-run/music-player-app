import 'dart:math';

import 'package:music_player/features/library/library.dart';
import 'package:music_player/features/loudness/loudness_controller.dart';
import 'package:music_player/features/playback/play_queue.dart';
import 'package:song_audio/song_audio.dart';

/// The songs that [song] makes an album with, in their order. Null if it
/// belongs to none: Android also files songs without tags under their folder.
List<Song>? albumSongs(Library library, Song song) =>
    song.isOnAlbum ? library.albumOf(song)?.songs : null;

/// Whether the song after the current one is also the next one on the album.
bool goesOnWithAlbum(PlayQueue queue, List<Song> album) {
  final current = queue.current;
  final next = queue.after.firstOrNull;
  if (current == null || next == null || queue.isShuffled) return false;
  final at = album.indexWhere((s) => s.path == current.song.path);
  return at >= 0 &&
      at + 1 < album.length &&
      album[at + 1].path == next.song.path;
}

/// Whether the current song plays next to its neighbour on the album, as it
/// does when the user listens to the album or a part of it.
bool isAlbumInOrder(PlayQueue queue, List<Song> album) {
  final current = queue.current;
  if (current == null || queue.isShuffled) return false;
  final at = album.indexWhere((s) => s.path == current.song.path);
  if (at < 0) return false;
  bool same(QueueEntry? entry, int index) =>
      entry != null &&
      index >= 0 &&
      index < album.length &&
      entry.song.path == album[index].path;
  return same(queue.after.firstOrNull, at + 1) ||
      same(queue.before.lastOrNull, at - 1);
}

/// The change in dB for [song]. With an [album], all of its songs change by
/// the same, which keeps the differences between them.
double levelingGain(
  Song song, {
  required LoudnessState loudness,
  required double targetLufs,
  List<Song>? album,
}) {
  final own = loudness.of(song);
  // Until the whole album is measured, its gain would keep changing.
  if (album == null || !album.every(loudness.isMeasured)) {
    return own?.gainFor(targetLufs) ?? 0;
  }
  final gain = Loudness.ofAlbum([
    for (final s in album)
      if (loudness.of(s) case final l?) (loudness: l, duration: s.duration),
  ]).gainFor(targetLufs);
  // Nobody knows the peaks of a song that could not be measured.
  return own == null ? min(gain, 0) : gain;
}
