import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:music_player/features/discover/similar_songs.dart';
import 'package:music_player/features/library/library.dart';
import 'package:music_player/features/playback/play_history.dart';
import 'package:music_player/features/playlists/m3u.dart';
import 'package:music_player/features/playlists/playlist.dart';
import 'package:music_player/features/record/play_record.dart';
import 'package:song_audio/song_audio.dart';

import '../fakes.dart';

Iterable<String> _titles(List<Song> songs) => songs.map((s) => s.title);

void main() {
  group('曲の一覧', () {
    final library = Library([
      song('さくら', artist: '花', album: '春', albumId: 1, track: 2),
      song('アオイ', artist: '花', album: '春', albumId: 1, track: 1, addedAt: 9),
      song('Blue', artist: 'Ｙｕｋｉ', album: 'Best', albumId: 2),
      song('Red', artist: 'Ken', album: 'Best', albumId: 3),
      song('録音'),
    ]);

    test('アルバムは曲順に並べ、同じ名前の別のアルバムと混ぜない', () {
      expect(library.albums.map((a) => a.name), ['Best', 'Best', '春']);
      expect(_titles(library.albums.last.songs), ['アオイ', 'さくら']);
    });

    test('タグのない曲は、アルバムとアーティストの一覧に入れない', () {
      expect(library.artists.map((a) => a.name), ['Ken', 'Ｙｕｋｉ', '花']);
    });

    test('ひらがなとカタカナ、全角と半角、大文字と小文字を区別せずに探す', () {
      expect(_titles(library.search('サクラ')), ['さくら']);
      expect(_titles(library.search('yuki')), ['Blue']);
      expect(_titles(library.search('best　red')), ['Red']);
      expect(library.search('  '), isEmpty);
    });

    test('並び順を選べる', () {
      expect(_titles(library.ordered(.added)).first, 'アオイ');
      expect(_titles(library.ordered(.artist)).last, '録音');
    });
  });

  group('ジャンルとフォルダー', () {
    test('ジャンルは、大文字と小文字、全角と半角が違ってもまとめる', () {
      final library = Library([
        song('1', artist: 'B', genre: 'Rock'),
        song('2', artist: 'A', genre: 'ＲＯＣＫ'),
        song('3', genre: 'Jazz'),
        song('4'),
      ]);
      expect(library.genres.map((g) => g.name), ['Jazz', 'Rock']);
      expect(_titles(library.genres.last.songs), ['2', '1']);
    });

    List<(String, String?)> folders(List<Song> songs) => [
      for (final f in Library(songs).folders) (f.name, f.subtitle),
    ];

    test('フォルダーは、同じ名前でも場所ごとに分ける', () {
      expect(
        folders([
          song('a', folder: '/storage/emulated/0/Music/花/CD1'),
          song('b', folder: '/storage/emulated/0/Music/月/CD1'),
          song('c', folder: '/storage/emulated/0/Music'),
        ]),
        [('CD1', 'Music/月・1曲'), ('CD1', 'Music/花・1曲'), ('Music', '1曲')],
      );
    });

    test('端末とSDカードの直下は、分かる名前にする', () {
      expect(
        folders([
          song('a', folder: '/storage/emulated/0'),
          song('b', folder: '/storage/12AB-34CD'),
          song('c', folder: '/storage/12AB-34CD/Music'),
          song('d', folder: ''),
        ]),
        unorderedEquals([
          ('内部ストレージ', '1曲'),
          ('SDカード', '1曲'),
          ('Music', 'SDカード・1曲'),
          ('/', '1曲'),
        ]),
      );
    });

    test('フォルダーの曲は、ファイル名の番号順に並べる', () {
      final library = Library([song('10 終'), song('2 中'), song('1 始')]);
      expect(_titles(library.folders.single.songs), ['1 始', '2 中', '10 終']);
    });
  });

  group('M3U', () {
    final library = Library([
      song('01', artist: 'A', folder: '/storage/emulated/0/Music/X'),
      song('01', artist: 'B', folder: '/storage/emulated/0/Music/Y'),
      song('空 の歌', artist: 'C'),
    ]);

    test('書き出したものを、同じ順で読み戻せる', () {
      final songs = library.songs.reversed.toList();
      final result = decodeM3u(encodeM3u(songs), library);
      expect(result.songs.map((s) => s.path), songs.map((s) => s.path));
      expect(result.missing, isEmpty);
    });

    M3uResult read(String text) => decodeM3u(utf8.encode(text), library);

    test('PCのパスでも、フォルダー名まで見て曲を選ぶ', () {
      final result = read(
        '\uFEFF#EXTM3U\r\nC:\\Users\\me\\Music\\Y\\01.mp3\r\n',
      );
      expect(result.songs.single.artist, 'B');
    });

    test('file:で始まる場所と、曲名の情報からも見つける', () {
      final result = read(
        'file:///sdcard/%E7%A9%BA%20%E3%81%AE%E6%AD%8C.mp3\n'
        '#EXTINF:240,C - 空 の歌\nhttp://example.com/x\n',
      );
      expect(_titles(result.songs), ['空 の歌', '空 の歌']);
    });

    test('どちらか決められない曲と、ない曲は、見つからなかったと伝える', () {
      final result = read('01.mp3\n#EXTINF:1,D - 夜\nnight.mp3\n');
      expect(result.songs, isEmpty);
      expect(result.missing, ['01.mp3', 'D - 夜']);
    });
  });

  group('似た曲', () {
    final seed = song('種', artist: 'A', genre: 'Rock', year: 2000);
    final sameArtist = song('同じ歌手', artist: 'A', genre: 'Pop');
    final sameGenre = song('同じジャンル', artist: 'B', genre: 'Rock', year: 2001);
    final olderGenre = song('古い', artist: 'B', genre: 'Rock', year: 1970);
    final sameYear = song('同じ年', artist: 'C', genre: 'Jazz', year: 2000);
    final library = [sameYear, olderGenre, sameGenre, seed, sameArtist];

    test('タグの近い順に並べ、年が近いだけの曲は選ばない', () {
      expect(_titles(similarSongs([seed], library: library)), [
        '同じ歌手',
        '同じジャンル',
        '古い',
      ]);
    });

    test('同じプレイリストの曲と、続けて聴いた曲も選ぶ', () {
      final heard = song('続けて聴いた');
      final listed = song('同じリスト');
      final later = song('翌日に聴いた');
      final start = DateTime(2027);
      final found = similarSongs(
        [seed],
        library: [heard, listed, later],
        playlists: Playlists(
          all: [
            Playlist(id: '1', name: '', paths: [seed.path, listed.path]),
          ],
        ),
        history: PlayHistory([
          (path: seed.path, at: start),
          (path: heard.path, at: start.add(const Duration(minutes: 5))),
          (path: later.path, at: start.add(const Duration(days: 1))),
        ]),
      );
      expect(_titles(found), ['同じリスト', '続けて聴いた']);
    });
  });

  test('よく聴く曲は、回数が同じなら最近聴いた順に並べる', () {
    final at = DateTime(2027);
    final history = PlayHistory([
      for (final path in ['a', 'b', 'a', 'c']) (path: path, at: at),
    ]);
    expect(history.mostPlayed, ['a', 'c', 'b']);
    expect(history.recent, ['c', 'a', 'b']);
  });

  group('再生の記録', () {
    final a = song('a', artist: '花');
    final b = song('b', artist: '花');
    final c = song('c', artist: '月');
    final d = song('d');
    final history = PlayHistory([
      (path: c.path, at: DateTime(2025, 12, 31, 23, 59)),
      (path: c.path, at: DateTime(2027)),
      (path: '/消した曲.mp3', at: DateTime(2027, 1, 31, 23, 59)),
      (path: a.path, at: DateTime(2027, 2)),
      (path: b.path, at: DateTime(2027, 2, 28)),
      (path: c.path, at: DateTime(2027, 2, 28)),
      (path: d.path, at: DateTime(2027, 2, 28)),
    ]);
    PlayRecord record(Period period) =>
        PlayRecord(period, history, Library([a, b, c, d]));

    test('月は日ごと、年は月ごと、全期間は年ごとに数える', () {
      final february = record(const Period(2027, 2));
      expect(february.bars, hasLength(28));
      expect(february.bars.first.count, 1);
      expect(february.bars.last.count, 3);
      expect(record(const Period(2027)).bars.map((b) => b.count), [
        2, 4, ...List.filled(10, 0), //
      ]);
      expect(record(const Period.all()).bars.map((b) => (b.label, b.count)), [
        ('2025', 1),
        ('2026', 0),
        ('2027', 6),
      ]);
    });

    test('消した曲も回数に含め、順位には入れない', () {
      final january = record(const Period(2027, 1));
      expect(january.total, 2);
      expect(january.missing, 1);
      expect(january.songs.map((s) => s.$1.title), ['c']);
    });

    test('アーティストは曲をまとめて数え、不明な曲は入れない', () {
      expect(record(const Period(2027, 2)).artists, [('花', 2), ('月', 1)]);
    });

    test('前後の月と年へ、年をまたいで移れる', () {
      expect(const Period(2027, 1).previous, const Period(2026, 12));
      expect(const Period(2026, 12).next, const Period(2027, 1));
      expect(const Period(2027).previous, const Period(2026));
    });
  });
}
