import 'package:app_kit/app_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:music_player/features/backup/backup.dart';
import 'package:music_player/features/library/library_controller.dart';
import 'package:music_player/features/moved_songs/moved_songs_controller.dart';
import 'package:music_player/features/playback/play_history.dart';
import 'package:music_player/features/playlists/places.dart';
import 'package:music_player/features/playlists/playlists_controller.dart';
import 'package:music_player/features/settings/settings_controller.dart';
import 'package:music_player/features/sound/equalizer_controller.dart';
import 'package:music_player/features/sound/sound_controller.dart';

final backupProvider = Provider<BackupController>(BackupController.new);

/// What a restored backup left open, and the way back.
typedef Restored = ({int missing, Future<void> Function() undo});

class BackupController {
  new(this._ref);

  final Ref _ref;

  /// Fails if anything can't be read: the user must not rely on half a backup.
  Future<Backup> create() => _library.exclusively(() async {
    final playlists = await _ref.read(playlistsProvider.future);
    final history = await _ref.read(playHistoryProvider.future);
    final sound = await _ref.read(soundProvider.future);
    final equalizer = await _ref.read(equalizerProvider.future);
    final places = await _ref.read(placesProvider.future);
    final wanted = {
      ...playlists.favorites,
      for (final p in playlists.all) ...p.paths,
      for (final p in history.plays) p.path,
      ...sound.paths,
      ...equalizer.paths,
      for (final p in places.values) p.path,
    };
    final songs = {
      for (final s in await _ref.read(missingSongsProvider.future)) s.path: s,
      for (final s in _library.scanned) s.path: s,
    };
    return Backup(
      createdAt: _ref.read(clockProvider)(),
      playlists: playlists,
      history: history,
      sound: sound,
      equalizer: equalizer,
      places: places,
      settings: await _ref.read(settingsProvider.future),
      songs: [for (final path in wanted) ?songs[path]],
    );
  });

  /// Replaces the user's records by those of [backup]: either all of them, or
  /// none if it fails.
  Future<Restored> restore(Backup backup) => _library.exclusively(() async {
    final store = await _ref.read(documentStoreProvider.future);
    // As they are saved, so that it also works if they can't be read.
    final before = {
      for (final name in _documents.keys) name: await store.read(name),
    };
    Future<void> goBack() async {
      for (final MapEntry(key: name, value: content) in before.entries) {
        await _documents[name]!(content);
      }
    }

    try {
      await _playlists.replace(backup.playlists);
      await _history.replace(backup.history);
      await _settings.replace(backup.settings);
      if (backup.sound case final sound?) await _sound.replace(sound);
      if (backup.equalizer case final equalizer?) {
        await _equalizer.replace(equalizer);
      }
      if (backup.places case final places?) await _places.replace(places);
      final missing = await _missing.takeOver(
        backup.songs,
        present: _library.scanned,
      );
      return (missing: missing, undo: () => _library.exclusively(goBack));
    } on Object {
      try {
        await goBack();
      } on Object catch (e) {
        debugPrint('Going back failed: $e');
      }
      rethrow;
    }
  });

  LibraryController get _library => _ref.read(libraryProvider.notifier);
  PlaylistsController get _playlists => _ref.read(playlistsProvider.notifier);
  PlayHistoryController get _history => _ref.read(playHistoryProvider.notifier);
  SettingsController get _settings => _ref.read(settingsProvider.notifier);
  SoundController get _sound => _ref.read(soundProvider.notifier);
  PlacesController get _places => _ref.read(placesProvider.notifier);
  EqualizerController get _equalizer => _ref.read(equalizerProvider.notifier);
  MissingSongsController get _missing =>
      _ref.read(missingSongsProvider.notifier);

  /// How to put back the content of each document.
  Map<String, Future<void> Function(String?)> get _documents => {
    _playlists.documentName: _playlists.replaceRaw,
    playHistoryDocument: _history.replaceRaw,
    _settings.documentName: _settings.replaceRaw,
    _sound.documentName: _sound.replaceRaw,
    _equalizer.documentName: _equalizer.replaceRaw,
    _places.documentName: _places.replaceRaw,
    _missing.documentName: _missing.replaceRaw,
  };
}
