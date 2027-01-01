import 'dart:async';
import 'dart:convert';

import 'package:app_kit/app_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:music_player/features/library/library_controller.dart';
import 'package:music_player/features/moved_songs/moves.dart';
import 'package:music_player/features/settings/settings_controller.dart';
import 'package:song_audio/song_audio.dart';

@immutable
class LoudnessState {
  const new({this.results = const {}, this.remaining = 0});

  /// By path. The value is null if the song could not be measured.
  final Map<String, ({int modifiedAt, Loudness? loudness})> results;

  /// Songs still to be measured.
  final int remaining;

  bool isMeasured(Song song) =>
      results[song.path]?.modifiedAt == song.modifiedAt;

  /// Null if the song is not measured yet, or can't be.
  Loudness? of(Song song) =>
      isMeasured(song) ? results[song.path]!.loudness : null;
}

final loudnessProvider =
    AsyncNotifierProvider<LoudnessController, LoudnessState>(
      LoudnessController.new,
    );

const _document = 'loudness.jsonl';

/// Measures every song once, in the background, one after the other.
class LoudnessController extends AsyncNotifier<LoudnessState> {
  /// Songs about to be played, measured before all others.
  List<Song> _urgent = const [];
  bool _running = false;

  @override
  Future<LoudnessState> build() async {
    final store = await ref.watch(documentStoreProvider.future);
    final results = <String, ({int modifiedAt, Loudness? loudness})>{};
    for (final r in decodeJsonLines(await store.read(_document))) {
      results[r['path'] as String] = (
        modifiedAt: r['modifiedAt'] as int,
        loudness: r['failed'] == true
            ? null
            : Loudness(
                lufs: (r['lufs'] as num?)?.toDouble(),
                peakDb: (r['peakDb'] as num?)?.toDouble(),
              ),
      );
    }
    ref
      ..listen(libraryProvider, (_, _) => _start())
      ..listen(settingsProvider, (_, _) => _start());
    Timer.run(_start);
    return LoudnessState(results: results);
  }

  void prioritize(List<Song> songs) {
    _urgent = songs;
    _start();
  }

  void _start() => unawaited(_run());

  Future<void> _run() async {
    if (_running || !ref.mounted) return;
    _running = true;
    try {
      await future;
      while (ref.mounted) {
        final song = _next();
        if (song == null) break;
        await _measure(song);
      }
    } on Object catch (e) {
      debugPrint('Measuring stopped: $e');
    } finally {
      _running = false;
    }
  }

  /// Also updates how many remain.
  Song? _next() {
    final current = state.requireValue;
    final wanted = ref.read(settingsProvider).value?.levelVolume ?? false;
    final songs = ref.read(libraryProvider).value?.songs ?? const [];
    final open = !wanted
        ? const <Song>[]
        : [
            for (final s in songs)
              if (!current.isMeasured(s)) s,
          ];
    if (open.length != current.remaining) {
      state = AsyncData(
        LoudnessState(results: current.results, remaining: open.length),
      );
    }
    if (open.isEmpty) return null;
    return _urgent.where((s) => !current.isMeasured(s)).firstOrNull ??
        open.first;
  }

  Future<void> _measure(Song song) async {
    Loudness? loudness;
    try {
      loudness = await ref.read(deviceMusicProvider).measureLoudness(song);
    } on Object catch (e) {
      // Remembered, or a broken file would be tried again at every start.
      debugPrint('Measuring ${song.path} failed: $e');
    }
    await _save({song: loudness});
  }

  /// Saves measuring moved songs again, unless the file has changed.
  Future<void> relink(List<Move> moves) async {
    final current = await future;
    await _save({
      for (final (:from, :to) in moves)
        if (from.size != 0 &&
            from.size == to.size &&
            current.isMeasured(from) &&
            !current.isMeasured(to))
          to: current.of(from),
    });
  }

  /// All in one go: a moved folder can hold thousands of songs.
  Future<void> _save(Map<Song, Loudness?> measured) async {
    if (measured.isEmpty || !ref.mounted) return;
    final store = await ref.read(documentStoreProvider.future);
    await store.append(
      _document,
      [
        for (final MapEntry(key: song, value: loudness) in measured.entries)
          jsonEncode({
            'path': song.path,
            'modifiedAt': song.modifiedAt,
            if (loudness == null) 'failed': true,
            'lufs': ?loudness?.lufs,
            'peakDb': ?loudness?.peakDb,
          }),
      ].join('\n'),
    );
    if (!ref.mounted) return;
    final current = state.requireValue;
    state = AsyncData(
      LoudnessState(
        results: {
          ...current.results,
          for (final MapEntry(key: song, value: loudness) in measured.entries)
            song.path: (modifiedAt: song.modifiedAt, loudness: loudness),
        },
        remaining: current.remaining,
      ),
    );
  }
}
