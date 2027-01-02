import 'dart:async';
import 'dart:convert';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:music_player/features/library/library.dart';
import 'package:music_player/features/library/library_controller.dart';
import 'package:music_player/features/playback/play_history.dart';
import 'package:music_player/features/playback/playback_controller.dart';
import 'package:music_player/features/playlists/auto_playlists.dart';
import 'package:music_player/features/playlists/places.dart';
import 'package:music_player/features/playlists/playlist.dart';
import 'package:music_player/features/playlists/playlists_controller.dart';
import 'package:music_player/features/settings/settings_controller.dart';
import 'package:rxdart/rxdart.dart';
import 'package:song_audio/song_audio.dart';

/// A longer list is split: it might not fit through Android's pipe to the
/// car, and nobody should scroll that far while driving.
@visibleForTesting
const longestCarList = 200;

const _page = 'android.media.browse.extra.PAGE';
const _pageSize = 'android.media.browse.extra.PAGE_SIZE';

/// How to show one item, whatever its list says. Not in audio_service.
@visibleForTesting
const singleItemHintKey = 'android.media.browse.CONTENT_STYLE_SINGLE_ITEM_HINT';

/// Null until the settings are read.
final _allowedProvider = Provider<bool?>(
  (ref) => ref.watch(settingsProvider.select((s) => s.value?.androidAuto)),
);

/// Songs to choose from or to play, and the ID of the playlist if they are one.
typedef _Found = ({List<Song> songs, String? playlist});

/// The app's music as Android Auto lists it: a tree whose nodes are known by
/// their IDs alone. An ID is JSON:
///
/// - `[kind, argument]` for a list, with the index to start from as a third
///   part if it is one part of a long list
/// - `['playlist', ID, 'resume']` to go on where it was left
/// - `[kind, argument, 'play', path]` for a song in that list, or without the
///   path for the whole list in random order
///
/// Nothing here throws, because audio_service can't pass errors on. Any app on
/// the device can ask, so there are no answers unless the user allows it.
class CarBrowser {
  new(this._container);

  final ProviderContainer _container;

  /// Keeps the covers open to the car for as long as the user allows it.
  void start() => _container.listen(_allowedProvider, (_, allowed) {
    if (allowed == null) return;
    unawaited(
      _container
          .read(deviceMusicProvider)
          .shareArtwork(allowed: allowed)
          .catchError((Object e) => debugPrint('Sharing covers failed: $e')),
    );
  }, fireImmediately: true);

  Future<bool> get _isAllowed async =>
      (await _container.read(settingsProvider.future)).androidAuto;

  PlaybackController get _playback =>
      _container.read(playbackProvider.notifier);
  Future<Library> get _library => _container.read(libraryProvider.future);
  Future<Playlists> get _playlists => _container.read(playlistsProvider.future);

  Future<List<MediaItem>> children(
    String id, [
    Map<String, dynamic>? options,
  ]) => _orEmpty(() async {
    if (!await _isAllowed) {
      // Otherwise it would look as if there were no music.
      return [
        if (id == AudioService.browsableRootId)
          _list(['off', null], 'スマートフォンの音楽帖の設定で、Android Autoをオンにしてください'),
      ];
    }
    final items = await _children(id);
    final page = options?[_page];
    final size = options?[_pageSize];
    if (page is! int || size is! int || page < 0 || size < 1) return items;
    return items.skip(page * size).take(size).toList();
  });

  /// By the ID of the list.
  final _changes = <String, BehaviorSubject<Map<String, dynamic>>>{};

  /// Reports that what [children] gives for [id] may have changed.
  ///
  /// audio_service never stops listening, so every list ever opened shares the
  /// same few listeners.
  ValueStream<Map<String, dynamic>> changes(String id) {
    if (_changes.isEmpty) {
      _container
        ..listen(_allowedProvider, (_, _) => _report(tabs: true))
        ..listen(libraryProvider, (_, _) => _report())
        ..listen(playlistsProvider, (_, _) => _report())
        ..listen(playHistoryProvider, (_, _) => _report(onlyHistory: true));
    }
    return _changes[id] ??= BehaviorSubject();
  }

  void _report({bool onlyHistory = false, bool tabs = false}) {
    for (final MapEntry(key: id, value: changes) in _changes.entries) {
      // Asking for the tabs reads the device again, which may end up here.
      if (id == AudioService.browsableRootId && !tabs) continue;
      final showsHistory = switch (_decoded(id)) {
        ['recent' || 'most' || 'playlists', ...] => true,
        _ => false,
      };
      if (!onlyHistory || showsHistory) changes.add(const {});
    }
  }

  Future<List<MediaItem>> _children(String id) async {
    if (id == AudioService.browsableRootId) {
      // The app's screen, which usually does this, may never have been open.
      unawaited(
        _container.read(libraryProvider.notifier).refresh().catchError((
          Object e,
        ) {
          debugPrint('Reading the music for the car failed: $e');
          return false;
        }),
      );
      return [
        _list(['playlists', null], 'プレイリスト'),
        _list(
          ['albums', null],
          'アルバム',
          extras: const {
            AndroidContentStyle.browsableHintKey:
                AndroidContentStyle.gridItemHintValue,
          },
        ),
        _list(['artists', null], 'アーティスト'),
        _list(['songs', null], '曲'),
      ];
    }
    if (_decoded(id) case [final String kind, final arg, ...final rest]) {
      final found = await _find(kind, arg);
      final items = found == null
          ? await _lists(kind)
          : [
              for (final s in found.songs)
                _song(s, [kind, arg, 'play', s.path]),
            ];
      if (rest case [final int from]) {
        return items.skip(from).take(longestCarList).toList();
      }
      return [
        if (found case (:final songs, playlist: final playlist?)
            when resumePoint(songs, await _place(playlist)) != null)
          MediaItem(id: jsonEncode([kind, arg, 'resume']), title: '続きから再生'),
        if (found != null && found.songs.length > 1)
          MediaItem(id: jsonEncode([kind, arg, 'play']), title: 'シャッフル再生'),
        if (items.length <= longestCarList)
          ...items
        else
          for (var i = 0; i < items.length; i += longestCarList)
            _part([kind, arg, i], items.skip(i).take(longestCarList)),
      ];
    }
    return const [];
  }

  /// The lists inside a list of lists.
  Future<List<MediaItem>> _lists(String kind) async {
    final library = await _library;
    switch (kind) {
      case 'playlists':
        final playlists = await _playlists;
        return [
          for (final auto in AutoPlaylist.values)
            if (await _find(auto.name, null) case final found?
                when found.songs.isNotEmpty)
              _group([auto.name, null], auto.label, found.songs),
          for (final p in playlists.all)
            if (library.at(p.paths) case final songs when songs.isNotEmpty)
              _group(['playlist', p.id], p.name, songs),
        ];
      case 'albums':
        return [for (final a in library.albums) _album(a)];
      case 'artists':
        return [for (final a in library.artists) _artist(a)];
    }
    return const [];
  }

  /// Null if there is no such list of songs.
  Future<_Found?> _find(String kind, Object? arg) async {
    final library = await _library;
    if (AutoPlaylist.values.asNameMap()[kind] case final auto?) {
      return (
        songs: auto.songs(
          library,
          favorites: auto == AutoPlaylist.favorites
              ? (await _playlists).favorites
              : const [],
          history: auto.needsHistory
              ? await _container.read(playHistoryProvider.future)
              : const PlayHistory(),
        ),
        playlist: null,
      );
    }
    final songs = switch (kind) {
      'songs' => library.songs,
      'search' => library.search('$arg'),
      'album' =>
        library.albums
            .where((a) => a.songs.first.albumId == arg)
            .firstOrNull
            ?.songs,
      'artist' =>
        library.artists.where((a) => a.name == arg).firstOrNull?.songs,
      'playlist' => switch ((await _playlists).find('$arg')) {
        final p? => library.at(p.paths),
        null => null,
      },
      _ => null,
    };
    if (songs == null) return null;
    return (songs: songs, playlist: kind == 'playlist' ? '$arg' : null);
  }

  /// Plays what was chosen from a list, and then the rest of that list. In
  /// order, as the car has no button to end an earlier shuffle.
  Future<void> play(String id) => _guarded(() async {
    if (!await _isAllowed) return;
    if (_decoded(id) case [
      final String kind,
      final arg,
      'play',
      ...final rest,
    ]) {
      final found = await _find(kind, arg);
      if (found == null) return;
      final (:songs, :playlist) = found;
      if (rest case [final String path]) {
        final start = songs.indexWhere((s) => s.path == path);
        if (start < 0) return;
        await _playback.playSongs(
          songs,
          start: start,
          shuffle: false,
          playlist: playlist,
        );
      } else {
        await _playback.playSongs(songs, shuffle: true, playlist: playlist);
      }
    } else if (_decoded(id) case [
      'playlist',
      final String playlist,
      'resume',
    ]) {
      if (await _find('playlist', playlist) case (:final songs, playlist: _)) {
        await _playback.resumePlaylist(songs, playlist, shuffle: false);
      }
    }
  });

  Future<Place?> _place(String playlist) async {
    try {
      return (await _container.read(placesProvider.future))[playlist];
    } on Object catch (e) {
      debugPrint('No place to go on from: $e');
      return null;
    }
  }

  Future<List<MediaItem>> search(String query) => _orEmpty(() async {
    if (!await _isAllowed) return const [];
    final library = await _library;
    final name = plainText(query.trim());
    if (name.isEmpty) return const [];
    bool matches(SongGroup g) => plainText(g.name).contains(name);
    return [
      for (final a in library.artists.where(matches).take(10)) _artist(a),
      for (final a in library.albums.where(matches).take(10)) _album(a),
      for (final s in library.search(query).take(100))
        _song(s, ['search', query, 'play', s.path]),
    ];
  });

  /// Plays what the driver asked for by voice. [extras] are the parts that
  /// Android made out. Returns false if there is nothing like it.
  Future<bool> playSpoken(String query, [Map<String, dynamic>? extras]) async {
    var played = false;
    await _guarded(() async {
      if (!await _isAllowed) return;
      await _playback.restored;
      if (query.trim().isEmpty) {
        // "Play some music"
        if (_container.read(playbackProvider).song != null) {
          await _playback.play();
        } else {
          await _playback.playSongs((await _library).songs, shuffle: true);
        }
        played = _container.read(playbackProvider).song != null;
        return;
      }
      String? part(String name) =>
          switch (extras?['android.intent.extra.$name']) {
            final String text when text.trim().isNotEmpty => text.trim(),
            _ => null,
          };
      final parts = [?part('title'), ?part('album'), ?part('artist')];
      for (final words in [
        ?part('playlist'),
        if (parts.isNotEmpty) parts.join(' '),
        query,
      ]) {
        final (:songs, :playlist) = await _named(words);
        if (songs.isEmpty) continue;
        await (playlist == null
            ? _playback.playSongs(songs, shuffle: false)
            : _playback.resumePlaylist(songs, playlist, shuffle: false));
        played = true;
        return;
      }
    });
    return played;
  }

  Future<_Found> _named(String words) async {
    final library = await _library;
    final name = plainText(words.trim());
    bool isIt(String other) => plainText(other.trim()) == name;

    for (final auto in AutoPlaylist.values) {
      if (isIt(auto.label)) return (await _find(auto.name, null))!;
    }
    for (final p in (await _playlists).all) {
      if (isIt(p.name)) return (songs: library.at(p.paths), playlist: p.id);
    }
    final songs = library.search(words);
    final titled = [
      for (final s in songs)
        if (isIt(s.title)) s,
    ];
    final group = titled.isNotEmpty
        ? null
        : [
            ...library.artists,
            ...library.albums,
            ...library.genres,
          ].where((g) => isIt(g.name)).firstOrNull;
    return (
      songs: group?.songs ?? {...titled, ...songs}.toList(),
      playlist: null,
    );
  }

  // What the car shows

  MediaItem _album(SongGroup album) => _group(
    ['album', album.songs.first.albumId],
    album.name,
    album.songs,
    subtitle: album.subtitle,
  );

  MediaItem _artist(SongGroup artist) =>
      _group(['artist', artist.name], artist.name, artist.songs);

  MediaItem _group(
    List<Object?> id,
    String name,
    List<Song> songs, {
    String? subtitle,
  }) => _list(
    id,
    name,
    subtitle: subtitle ?? '${songs.length}曲',
    cover: songs.first.sharedArtwork,
  );

  /// A row even among covers, where having none would show a warning sign.
  MediaItem _part(List<Object?> id, Iterable<MediaItem> items) => _list(
    id,
    '${items.first.title} 〜 ${items.last.title}',
    extras: const {singleItemHintKey: AndroidContentStyle.listItemHintValue},
  );

  MediaItem _list(
    List<Object?> id,
    String title, {
    String? subtitle,
    Uri? cover,
    Map<String, dynamic>? extras,
  }) => MediaItem(
    id: jsonEncode(id),
    title: title,
    displayTitle: title,
    displaySubtitle: subtitle,
    artUri: cover,
    playable: false,
    extras: extras,
  );

  MediaItem _song(Song song, List<Object?> id) => MediaItem(
    id: jsonEncode(id),
    title: song.title,
    displayTitle: song.title,
    displaySubtitle: song.artist,
    artUri: song.sharedArtwork,
  );

  static Object? _decoded(String id) {
    try {
      return jsonDecode(id);
    } on FormatException {
      return null;
    }
  }

  Future<List<MediaItem>> _orEmpty(
    Future<List<MediaItem>> Function() work,
  ) async {
    var items = const <MediaItem>[];
    await _guarded(() async => items = await work());
    return items;
  }

  Future<void> _guarded(Future<void> Function() work) async {
    try {
      await work();
    } on Object catch (e) {
      debugPrint('The car asked for something that failed: $e');
    }
  }
}
