import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:music_player/features/playback/play_history.dart';
import 'package:music_player/features/playlists/places.dart';
import 'package:music_player/features/playlists/playlist.dart';
import 'package:music_player/features/settings/settings_controller.dart';
import 'package:music_player/features/sound/equalizer.dart';
import 'package:music_player/features/sound/sound.dart';
import 'package:song_audio/song_audio.dart';

/// Not a backup, or one that this version of the app can't read. The message
/// is for the user.
class BackupException implements Exception {
  const new(this.message);

  final String message;

  @override
  String toString() => message;
}

const _app = 'music_player';
const _version = 1;

/// Everything that can't be found out again from the songs themselves.
@immutable
class Backup {
  const new({
    required this.createdAt,
    required this.playlists,
    required this.history,
    required this.settings,
    required this.songs,
    this.sound,
    this.equalizer,
    this.places,
  });

  /// Throws a [BackupException] unless all of it can be read.
  factory read(Uint8List bytes) {
    const unreadable = BackupException('音楽帖のバックアップではないか、ファイルが壊れています。');
    final Map<String, dynamic> json;
    try {
      json = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    } on Object {
      throw unreadable;
    }
    if (json['app'] != _app) throw unreadable;
    if (json['version'] case final int v when v > _version) {
      throw const BackupException('新しい版のアプリで作ったバックアップです。アプリを更新してから復元してください。');
    }
    try {
      return Backup(
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          json['createdAt'] as int,
        ),
        playlists: Playlists.fromJson(
          json['playlists'] as Map<String, dynamic>,
        ),
        history: PlayHistory([
          for (final p in json['plays'] as List)
            playFromJson(p as Map<String, dynamic>),
        ]),
        settings: Settings.fromJson(json['settings'] as Map<String, dynamic>),
        sound: switch (json['sound']) {
          null => null,
          final sound => SoundProfiles.fromJson(
            sound as Map<String, dynamic>,
            Sound.fromJson,
          ),
        },
        equalizer: switch (json['equalizer']) {
          null => null,
          final equalizer => EqualizerProfiles.fromJson(
            equalizer as Map<String, dynamic>,
            Equalizer.fromJson,
          ),
        },
        places: switch (json['places']) {
          null => null,
          final places => placesFromJson(places as Map<String, dynamic>),
        },
        songs: [
          for (final s in json['songs'] as List)
            Song.fromJson(s as Map<String, dynamic>),
        ],
      );
    } on Object {
      throw unreadable;
    }
  }

  final DateTime createdAt;
  final Playlists playlists;
  final PlayHistory history;
  final Settings settings;

  /// Null in backups of older versions, which did not have them.
  final SoundProfiles? sound;
  final EqualizerProfiles? equalizer;
  final Places? places;

  /// Those that the rest refers to, to find them again on another device.
  final List<Song> songs;

  Uint8List write() => utf8.encode(
    jsonEncode({
      'app': _app,
      'version': _version,
      'createdAt': createdAt.millisecondsSinceEpoch,
      'playlists': playlists.toJson(),
      'plays': [for (final p in history.plays) playToJson(p)],
      'settings': settings.toJson(),
      'sound': ?sound?.toJson((s) => s.toJson()),
      'equalizer': ?equalizer?.toJson((e) => e.toJson()),
      'places': ?switch (places) {
        null => null,
        final places => placesToJson(places),
      },
      'songs': [for (final s in songs) s.toJson()],
    }),
  );
}
