import 'package:music_player/features/library/library.dart';
import 'package:music_player/features/playback/play_history.dart';
import 'package:song_audio/song_audio.dart';

const _longest = 100;

/// Playlists that fill themselves.
enum AutoPlaylist {
  favorites('お気に入り'),
  most('よく聴く曲', needsHistory: true),
  recent('最近聴いた曲', needsHistory: true),
  added('最近追加した曲');

  new(this.label, {this.needsHistory = false});
  final String label;
  final bool needsHistory;

  List<Song> songs(
    Library library, {
    required List<String> favorites,
    required PlayHistory history,
  }) => switch (this) {
    .favorites => library.at(favorites),
    .most => library.at(history.mostPlayed).take(_longest).toList(),
    .recent => library.at(history.recent).take(_longest).toList(),
    .added => library.ordered(SongOrder.added).take(_longest).toList(),
  };
}
