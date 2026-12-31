import 'dart:convert';

import 'package:app_kit/app_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:music_player/features/library/library.dart';
import 'package:song_audio/song_audio.dart';

final deviceMusicProvider = Provider<DeviceMusic>(
  (ref) => const AndroidDeviceMusic(),
);

final libraryProvider = AsyncNotifierProvider<LibraryController, Library>(
  LibraryController.new,
);

const _document = 'library.json';

/// Shorter sounds are ringtones and the like.
const _shortestSong = Duration(seconds: 20);

class LibraryController extends AsyncNotifier<Library> {
  final _queue = SerialQueue();

  /// Starts from the last scan, so that there is something to play at once,
  /// even if a headset started the app without a screen.
  @override
  Future<Library> build() async {
    final store = await ref.watch(documentStoreProvider.future);
    final raw = await store.read(_document);
    if (raw == null) return Library(const [], allowed: false);
    try {
      return Library([
        for (final s in jsonDecode(raw) as List)
          Song.fromJson(s as Map<String, dynamic>),
      ]);
    } on Object catch (e) {
      // Only a copy of what the next scan finds anyway.
      debugPrint('Reading the last scan failed: $e');
      return Library(const [], allowed: false);
    }
  }

  /// Reads the device's music again. With [ask], asks for permission if
  /// needed. Returns whether the app may read the music.
  Future<bool> refresh({bool ask = false}) => _queue.add(() async {
    final before = await future;
    final device = ref.read(deviceMusicProvider);
    final allowed = ask
        ? await device.requestPermission()
        : await device.hasPermission();
    if (!allowed) {
      if (ref.mounted) state = AsyncData(Library(const [], allowed: false));
      return false;
    }
    final songs = [
      for (final s in await device.scan())
        if (s.duration >= _shortestSong) s,
    ];
    final after = Library(songs);
    final json = jsonEncode([for (final s in after.songs) s.toJson()]);
    if (before.allowed &&
        json == jsonEncode([for (final s in before.songs) s.toJson()])) {
      return true;
    }
    if (ref.mounted) state = AsyncData(after);
    final store = await ref.read(documentStoreProvider.future);
    await store.write(_document, json);
    return true;
  });
}

/// The cover picture's file, by [Song.artworkKey]; null if there is none.
// The type of a family has no public name.
// ignore: specify_nonobvious_property_types
final artworkProvider = FutureProvider.family<Uri?, String>((ref, key) async {
  final songs = ref.watch(_songByArtworkProvider);
  final song = songs[key];
  if (song == null) return null;
  try {
    return await ref.watch(deviceMusicProvider).artwork(song);
  } on Object catch (e) {
    debugPrint('No cover for ${song.path}: $e');
    return null;
  }
});

final _songByArtworkProvider = Provider<Map<String, Song>>((ref) {
  final songs = ref.watch(libraryProvider).value?.songs ?? const [];
  return {for (final s in songs) s.artworkKey: s};
});
