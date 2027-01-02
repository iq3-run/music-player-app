import 'package:app_kit/app_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:music_player/features/moved_songs/moves.dart';
import 'package:song_audio/song_audio.dart';

/// How far a playlist was played: the song's path and the time in it.
typedef Place = ({String path, Duration position});

/// Less than this is not worth going back to, nor left to be heard.
const _negligible = Duration(seconds: 5);

/// Where to go on in [songs], the playlist as it is now. Null if that is the
/// beginning: nothing was played, all of it was, or the song is gone.
({int start, Duration position})? resumePoint(List<Song> songs, Place? place) {
  if (place == null) return null;
  final index = songs.indexWhere((s) => s.path == place.path);
  if (index < 0) return null;
  if (songs[index].duration - place.position <= _negligible) {
    return index + 1 < songs.length
        ? (start: index + 1, position: Duration.zero)
        : null;
  }
  if (index == 0 && place.position < _negligible) return null;
  return (start: index, position: place.position);
}

/// By the playlists' IDs.
final placesProvider = AsyncNotifierProvider<PlacesController, Places>(
  PlacesController.new,
);

typedef Places = Map<String, Place>;

Places placesFromJson(Map<String, dynamic> json) => {
  for (final MapEntry(key: id, :value) in json.entries)
    if (value case {'path': final String path, 'ms': final int ms})
      id: (path: path, position: Duration(milliseconds: ms)),
};

Map<String, Object?> placesToJson(Places places) => {
  for (final MapEntry(key: id, value: place) in places.entries)
    id: {'path': place.path, 'ms': place.position.inMilliseconds},
};

class PlacesController extends DocumentNotifier<Places> {
  @override
  String get documentName => 'places.json';

  @override
  Places get initialValue => const {};

  @override
  Places decode(Object? json) => placesFromJson(json! as Map<String, dynamic>);

  @override
  Object? encode(Places value) => placesToJson(value);

  Future<void> remember(String playlist, Place place) async {
    if ((await future)[playlist] == place) return;
    await mutate((places) => {...places, playlist: place});
  }

  Future<void> relink(List<Move> moves) async {
    final paths = {for (final m in moves) m.from.path: m.to.path};
    if (!(await future).values.any((p) => paths.containsKey(p.path))) return;
    await mutate(
      (places) => places.map(
        (id, p) =>
            MapEntry(id, (path: paths[p.path] ?? p.path, position: p.position)),
      ),
    );
  }
}
