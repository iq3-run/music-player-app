import 'package:app_kit/app_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:music_player/features/library/library_controller.dart';
import 'package:music_player/features/loudness/loudness_controller.dart';
import 'package:music_player/features/moved_songs/moves.dart';
import 'package:music_player/features/playback/play_history.dart';
import 'package:music_player/features/playback/playback_controller.dart';
import 'package:music_player/features/playlists/places.dart';
import 'package:music_player/features/playlists/playlists_controller.dart';
import 'package:music_player/features/sound/equalizer_controller.dart';
import 'package:music_player/features/sound/sound_controller.dart';
import 'package:song_audio/song_audio.dart';

/// Songs that were there once. A moved song can turn up only after a later
/// scan, and the library no longer knows it by then.
final missingSongsProvider =
    AsyncNotifierProvider<MissingSongsController, List<Song>>(
      MissingSongsController.new,
    );

class MissingSongsController extends DocumentNotifier<List<Song>> {
  @override
  String get documentName => 'missing.json';

  @override
  List<Song> get initialValue => const [];

  @override
  List<Song> decode(Object? json) => [
    for (final s in json! as List) Song.fromJson(s as Map<String, dynamic>),
  ];

  @override
  Object? encode(List<Song> value) => [for (final s in value) s.toJson()];

  /// Takes in a new scan. Everything that refers to a moved song is changed
  /// before this completes; doing it again after a failure does no harm.
  Future<void> follow({
    required List<Song> before,
    required List<Song> after,
  }) async {
    final known = {for (final s in before) s.path};
    final present = {for (final s in after) s.path};
    final remembered = await future;
    final missing = {
      for (final s in [...remembered, ...before])
        if (!present.contains(s.path)) s.path: s,
    };
    final moves = findMoves(missing.values.toList(), [
      for (final s in after)
        if (!known.contains(s.path)) s,
    ]);
    if (moves.isNotEmpty) await _relink(moves);
    for (final move in moves) {
      missing.remove(move.from.path);
    }
    if (missing.length != remembered.length ||
        !remembered.every((s) => missing.containsKey(s.path))) {
      await mutate((_) => missing.values.toList());
    }
    if (moves.isNotEmpty && ref.mounted) {
      ref.read(followedMovesProvider.notifier).report(moves);
    }
  }

  /// Makes the records of a backup fit this device, which has the [present]
  /// songs. Returns how many of the backup's [songs] were not found.
  Future<int> takeOver(List<Song> songs, {required List<Song> present}) async {
    final paths = {for (final s in present) s.path};
    final missing = [
      for (final s in songs)
        if (!paths.contains(s.path)) s,
    ];
    // A song that the backup knows by this path is not another one, moved.
    final known = {for (final s in songs) s.path};
    final moves = findMoves(missing, [
      for (final s in present)
        if (!known.contains(s.path)) s,
    ]);
    if (moves.isNotEmpty) await _relink(moves);
    final found = {for (final m in moves) m.from.path};
    final left = [
      for (final s in missing)
        if (!found.contains(s.path)) s,
    ];
    await replace(left);
    return left.length;
  }

  /// Whether linking another song to [song] would mix up their records, which
  /// can't be undone.
  Future<bool> hasRecords(Song song) async {
    final playlists = await ref.read(playlistsProvider.future);
    final history = await ref.read(playHistoryProvider.future);
    final sound = await ref.read(soundProvider.future);
    final equalizer = await ref.read(equalizerProvider.future);
    return sound.songs.containsKey(song.path) ||
        equalizer.songs.containsKey(song.path) ||
        playlists.favorites.contains(song.path) ||
        playlists.all.any((p) => p.paths.contains(song.path)) ||
        history.plays.any((p) => p.path == song.path);
  }

  /// The user says that [missing] is now [found]. Several songs can become
  /// one: that is what tidying up copies looks like.
  Future<void> link(Song missing, Song found) async {
    await _relink([(from: missing, to: found)]);
    await forget(missing);
  }

  Future<void> forget(Song missing) => mutate(
    (current) => [
      for (final s in current)
        if (s.path != missing.path) s,
    ],
  );

  Future<void> _relink(List<Move> moves) async {
    await ref.read(playlistsProvider.notifier).relink(moves);
    await ref.read(placesProvider.notifier).relink(moves);
    await ref.read(playHistoryProvider.notifier).relink(moves);
    await ref.read(loudnessProvider.notifier).relink(moves);
    await ref.read(soundProvider.notifier).relink(moves);
    await ref.read(equalizerProvider.notifier).relink(moves);
    await ref.read(playbackProvider.notifier).relink(moves);
  }
}

/// What the last scan that found moved songs did, to tell the user.
final followedMovesProvider = NotifierProvider<FollowedMoves, List<Move>>(
  FollowedMoves.new,
);

class FollowedMoves extends Notifier<List<Move>> {
  @override
  List<Move> build() => const [];

  // A setter could not be told apart from a change of the value.
  // ignore: use_setters_to_change_properties
  void report(List<Move> moves) => state = moves;
}

/// Missing songs that the user has to decide about. Songs that are in no
/// playlist and have no settings of their own are not worth a question.
final unsureMovesProvider =
    Provider<List<({Song missing, List<Song> candidates})>>((ref) {
      final missing = ref.watch(missingSongsProvider).value ?? const [];
      final playlists = ref.watch(playlistsProvider).value;
      final library = ref.watch(libraryProvider).value;
      if (missing.isEmpty || playlists == null || library == null) {
        return const [];
      }
      final wanted = {
        ...playlists.favorites,
        for (final p in playlists.all) ...p.paths,
        ...?ref.watch(soundProvider).value?.songs.keys,
        ...?ref.watch(equalizerProvider).value?.songs.keys,
      };
      return findCandidates(
        missing.where((s) => wanted.contains(s.path)),
        library.songs,
      );
    });
