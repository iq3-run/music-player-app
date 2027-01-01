import 'package:app_kit/app_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:music_player/features/moved_songs/moves.dart';
import 'package:music_player/features/playlists/playlist.dart';

final playlistsProvider = AsyncNotifierProvider<PlaylistsController, Playlists>(
  PlaylistsController.new,
);

class PlaylistsController extends DocumentNotifier<Playlists> {
  @override
  String get documentName => 'playlists.json';

  @override
  Playlists get initialValue => const Playlists();

  @override
  Playlists decode(Object? json) {
    final map = json! as Map<String, dynamic>;
    return Playlists(
      all: [
        for (final p in map['playlists'] as List)
          Playlist.fromJson(p as Map<String, dynamic>),
      ],
      favorites: (map['favorites'] as List).cast<String>(),
    );
  }

  @override
  Object? encode(Playlists value) => {
    'playlists': [for (final p in value.all) p.toJson()],
    'favorites': value.favorites,
  };

  Future<void> create(String name, [List<String> paths = const []]) {
    final id = '${ref.read(clockProvider)().microsecondsSinceEpoch}';
    return put(Playlist(id: id, name: name, paths: paths));
  }

  /// Adds [playlist], or replaces the one with the same ID in its place.
  Future<void> put(Playlist playlist, {int? index}) => mutate((current) {
    final all = [...current.all];
    final at = all.indexWhere((p) => p.id == playlist.id);
    if (at >= 0) {
      all[at] = playlist;
    } else {
      all.insert(index ?? all.length, playlist);
    }
    return Playlists(all: all, favorites: current.favorites);
  });

  Future<void> _edit(String id, Playlist Function(Playlist) change) => mutate(
    (current) => Playlists(
      all: [
        for (final p in current.all)
          if (p.id == id) change(p) else p,
      ],
      favorites: current.favorites,
    ),
  );

  Future<void> rename(String id, String name) =>
      _edit(id, (p) => p.copyWith(name: name));

  /// Songs already in the playlist are not added twice.
  Future<void> addSongs(String id, Iterable<String> paths) =>
      _edit(id, (p) => p.copyWith(paths: {...p.paths, ...paths}.toList()));

  Future<void> removeSong(String id, String path) =>
      _edit(id, (p) => p.copyWith(paths: [...p.paths]..remove(path)));

  /// Puts [path] right before [before], or at the end. Songs the user can't
  /// see, because they are missing, keep their neighbours.
  Future<void> moveSong(String id, String path, {String? before}) =>
      _edit(id, (p) {
        final paths = [...p.paths]..remove(path);
        final at = before == null ? -1 : paths.indexOf(before);
        paths.insert(at < 0 ? paths.length : at, path);
        return p.copyWith(paths: paths);
      });

  Future<void> delete(String id) => mutate(
    (current) => Playlists(
      all: [
        for (final p in current.all)
          if (p.id != id) p,
      ],
      favorites: current.favorites,
    ),
  );

  /// A song that is already there under its new path stays there only once.
  Future<void> relink(List<Move> moves) async {
    final paths = {for (final m in moves) m.from.path: m.to.path};
    List<String> changed(List<String> old) =>
        {for (final p in old) paths[p] ?? p}.toList();
    bool affected(List<String> old) => old.any(paths.containsKey);

    final current = await future;
    if (!affected(current.favorites) &&
        !current.all.any((p) => affected(p.paths))) {
      return;
    }
    await mutate(
      (current) => Playlists(
        all: [
          for (final p in current.all)
            if (affected(p.paths)) p.copyWith(paths: changed(p.paths)) else p,
        ],
        favorites: changed(current.favorites),
      ),
    );
  }

  Future<void> toggleFavorite(String path) => mutate((current) {
    final favorites = [...current.favorites];
    if (!favorites.remove(path)) favorites.insert(0, path);
    return Playlists(all: current.all, favorites: favorites);
  });
}
