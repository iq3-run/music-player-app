import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:song_audio/song_audio.dart';

/// One place in the queue. The same song can be in it several times. The
/// playlist is the ID of the one it was started from, if any.
typedef QueueEntry = ({String id, Song song, String? playlist});

/// What plays, in the order it plays in: shuffling reorders the entries, so
/// the list on screen is always what comes next.
@immutable
class PlayQueue {
  const new({this.entries = const [], this.index = 0, this.unshuffled});

  factory of(
    List<Song> songs, {
    required String Function() newId,
    String? playlist,
  }) => PlayQueue(
    entries: [
      for (final s in songs) (id: newId(), song: s, playlist: playlist),
    ],
  );

  final List<QueueEntry> entries;

  /// 0 if there are no entries.
  final int index;

  /// The ids in their order before shuffling; null if not shuffled.
  final List<String>? unshuffled;

  bool get isShuffled => unshuffled != null;
  QueueEntry? get current => entries.isEmpty ? null : entries[index];
  List<QueueEntry> get before => entries.sublist(0, index);
  List<QueueEntry> get after =>
      entries.isEmpty ? const [] : entries.sublist(index + 1);

  PlayQueue at(int index) =>
      PlayQueue(entries: entries, index: index, unshuffled: unshuffled);

  /// The current song goes first and plays on.
  PlayQueue shuffle(Random random) {
    final current = this.current;
    if (current == null) return const PlayQueue(unshuffled: []);
    return PlayQueue(
      entries: [
        current,
        ...[...before, ...after]..shuffle(random),
      ],
      unshuffled: unshuffled ?? [for (final e in entries) e.id],
    );
  }

  PlayQueue unshuffle() {
    final order = unshuffled;
    if (order == null) return this;
    final byId = {for (final e in entries) e.id: e};
    final restored = [for (final id in order) ?byId[id]];
    return _keepingCurrent(restored, null);
  }

  /// Also in the unshuffled order: after the current song, or at the end.
  PlayQueue insert(List<QueueEntry> added, {required bool next}) {
    if (entries.isEmpty) {
      return PlayQueue(
        entries: added,
        unshuffled: isShuffled ? [for (final e in added) e.id] : null,
      );
    }
    final ids = [for (final e in added) e.id];
    final order = unshuffled == null ? null : [...unshuffled!];
    order?.insertAll(next ? order.indexOf(current!.id) + 1 : order.length, ids);
    return PlayQueue(
      entries: [...entries]
        ..insertAll(next ? index + 1 : entries.length, added),
      index: index,
      unshuffled: order,
    );
  }

  /// [to] is the index after the entry has been taken out.
  PlayQueue move(int from, int to) {
    final moved = [...entries];
    moved.insert(to, moved.removeAt(from));
    return _keepingCurrent(moved, unshuffled);
  }

  /// Removing the current song makes the next one current, or the one before
  /// if it was the last.
  PlayQueue removeAt(int removed) {
    final id = entries[removed].id;
    final left = [...entries]..removeAt(removed);
    final next = removed < index ? index - 1 : index;
    return PlayQueue(
      entries: left,
      index: left.isEmpty ? 0 : min(next, left.length - 1),
      unshuffled: unshuffled == null ? null : ([...unshuffled!]..remove(id)),
    );
  }

  /// Takes over what a new scan found out about the songs.
  PlayQueue updated(Map<String, Song> byPath) => PlayQueue(
    entries: [
      for (final e in entries)
        (id: e.id, song: byPath[e.song.path] ?? e.song, playlist: e.playlist),
    ],
    index: index,
    unshuffled: unshuffled,
  );

  PlayQueue _keepingCurrent(List<QueueEntry> entries, List<String>? order) =>
      PlayQueue(
        entries: entries,
        index: max(0, entries.indexWhere((e) => e.id == current?.id)),
        unshuffled: order,
      );
}
