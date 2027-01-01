import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:music_player/features/library/library_controller.dart';
import 'package:song_audio/song_audio.dart';

/// The lyrics of the song at a path; null if it has none. Read again whenever
/// they are opened, as the user may have added a file.
// The type of a family has no public name.
// ignore: specify_nonobvious_property_types
final lyricsProvider = FutureProvider.autoDispose.family<Lyrics?, String>((
  ref,
  path,
) async {
  final song = ref.watch(
    libraryProvider.select((library) => library.value?.byPath[path]),
  );
  if (song == null) return null;
  final text = await ref.watch(deviceMusicProvider).lyrics(song);
  return text == null ? null : Lyrics.parse(text);
});
