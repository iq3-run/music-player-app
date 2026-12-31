/// The app's widgets on the Android home screen.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

@immutable
class WidgetPlayback {
  const new({
    required this.title,
    required this.playing,
    this.artist,
    this.cover,
    this.progress = 0,
  });

  final String title;
  final String? artist;

  /// A file.
  final Uri? cover;
  final bool playing;

  /// From 0 to 1.
  final double progress;
}

@immutable
class WidgetPlaylist {
  const new({
    required this.id,
    required this.name,
    required this.songCount,
    this.cover,
  });

  final String id;
  final String name;
  final int songCount;

  /// A file.
  final Uri? cover;
}

/// What the user can do on a widget.
abstract interface class WidgetCommands {
  Future<void> toggle();
  Future<void> next();
  Future<void> previous();
  Future<void> playPlaylist(String id);
}

abstract interface class MusicWidgets {
  /// Null if there is no song.
  Future<void> showPlayback(WidgetPlayback? playback);

  Future<void> showPlaylists(List<WidgetPlaylist> playlists);

  /// Also delivers what was pressed while the app was still starting.
  Future<void> listen(WidgetCommands commands);
}

class AndroidMusicWidgets implements MusicWidgets {
  const new();

  static const _channel = MethodChannel('music_widgets');

  @override
  Future<void> showPlayback(WidgetPlayback? playback) =>
      _channel.invokeMethod('showPlayback', {
        'title': playback?.title,
        'artist': playback?.artist,
        'cover': _path(playback?.cover),
        'playing': playback?.playing ?? false,
        'permille': ((playback?.progress ?? 0).clamp(0, 1) * 1000).round(),
      });

  @override
  Future<void> showPlaylists(List<WidgetPlaylist> playlists) =>
      _channel.invokeMethod('showPlaylists', [
        for (final p in playlists)
          {
            'id': p.id,
            'name': p.name,
            'songCount': p.songCount,
            'cover': _path(p.cover),
          },
      ]);

  @override
  Future<void> listen(WidgetCommands commands) {
    _channel.setMethodCallHandler(
      (call) => switch (call.method) {
        'toggle' => commands.toggle(),
        'next' => commands.next(),
        'previous' => commands.previous(),
        'playPlaylist' => commands.playPlaylist(call.arguments as String),
        _ => throw MissingPluginException(call.method),
      },
    );
    return _channel.invokeMethod('ready');
  }

  static String? _path(Uri? cover) =>
      cover != null && cover.isScheme('file') ? cover.toFilePath() : null;
}
