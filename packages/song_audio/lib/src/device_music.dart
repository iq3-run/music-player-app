import 'package:flutter/services.dart';
import 'package:song_audio/src/loudness.dart';
import 'package:song_audio/src/song.dart';

/// The music and the media volume of the device.
abstract interface class DeviceMusic {
  Future<bool> hasPermission();

  /// Asks the user if needed. Android stops showing the question after two
  /// refusals, and this then returns false at once.
  Future<bool> requestPermission();

  Future<List<Song>> scan();

  /// Null if the song has no cover picture.
  Future<Uri?> artwork(Song song);

  /// Whether other apps may read the covers at [Song.sharedArtwork]. Android
  /// remembers it; at first they may not.
  Future<void> shareArtwork({required bool allowed});

  /// From the .lrc file next to the song, or else from its tags. Null if there
  /// are none. `Lyrics.parse` makes sense of the text.
  Future<String?> lyrics(Song song);

  /// Lets the user choose a folder whose .lrc files may be read, including
  /// those in the folders inside. Android hides them otherwise. Returns false
  /// if the user cancels.
  Future<bool> chooseLyricsFolder();

  /// Reads the whole song, which takes seconds. Requests are handled one at a
  /// time. Throws if the song can't be decoded.
  Future<Loudness> measureLoudness(Song song);

  /// From 0 to 1.
  Future<double> volume();
  Future<void> setVolume(double volume);
}

class AndroidDeviceMusic implements DeviceMusic {
  const new();

  static const _channel = MethodChannel('song_audio');

  @override
  Future<bool> hasPermission() async =>
      (await _channel.invokeMethod<bool>('hasPermission'))!;

  @override
  Future<bool> requestPermission() async =>
      (await _channel.invokeMethod<bool>('requestPermission'))!;

  @override
  Future<List<Song>> scan() async => [
    for (final song in (await _channel.invokeListMethod<Object?>('scan'))!)
      Song.fromJson((song! as Map).cast<String, dynamic>()),
  ];

  @override
  Future<Uri?> artwork(Song song) async {
    final path = await _channel.invokeMethod<String>('artwork', {
      'uri': song.uri,
      'key': song.artworkKey,
    });
    return path == null ? null : Uri.file(path);
  }

  @override
  Future<void> shareArtwork({required bool allowed}) =>
      _channel.invokeMethod('shareArtwork', allowed);

  @override
  Future<String?> lyrics(Song song) => _channel.invokeMethod<String>('lyrics', {
    'uri': song.uri,
    'path': song.path,
  });

  @override
  Future<bool> chooseLyricsFolder() async =>
      (await _channel.invokeMethod<bool>('chooseLyricsFolder'))!;

  @override
  Future<Loudness> measureLoudness(Song song) async {
    final result = (await _channel.invokeMapMethod<String, double>(
      'measureLoudness',
      {'uri': song.uri},
    ))!;
    return Loudness(lufs: result['lufs'], peakDb: result['peakDb']);
  }

  @override
  Future<double> volume() async =>
      (await _channel.invokeMethod<double>('volume'))!;

  @override
  Future<void> setVolume(double volume) =>
      _channel.invokeMethod('setVolume', volume);
}
