import 'package:flutter/foundation.dart';
import 'package:music_player/features/library/library.dart';
import 'package:music_player/features/playback/play_history.dart';
import 'package:song_audio/song_audio.dart';

/// A month, a year, or all time.
@immutable
class Period {
  const new(int this.year, [this.month]);

  const new all() : year = null, month = null;

  new monthOf(DateTime at) : this(at.year, at.month);

  final int? year;
  final int? month;

  String get label => switch ((year, month)) {
    (null, _) => 'すべての記録',
    (final year?, null) => '$year年',
    (final year?, final month?) => '$year年$month月',
  };

  bool contains(DateTime at) =>
      (year == null || at.year == year) && (month == null || at.month == month);

  Period get previous => _moved(-1);
  Period get next => _moved(1);

  Period _moved(int by) => switch ((year, month)) {
    (null, _) => this,
    (final year?, null) => Period(year + by),
    (final year?, final month?) => Period.monthOf(DateTime(year, month + by)),
  };

  @override
  bool operator ==(Object other) =>
      other is Period && other.year == year && other.month == month;

  @override
  int get hashCode => Object.hash(year, month);
}

/// One bar of the chart. Its period is what it stands for, null for a day.
typedef RecordBar = ({String label, String unit, int count, Period? period});

/// What was played in [period].
class PlayRecord {
  new(this.period, PlayHistory history, Library library)
    : _plays = [
        for (final p in history.plays)
          if (period.contains(p.at)) p,
      ],
      _library = library;

  final Period period;
  final List<Play> _plays;
  final Library _library;

  int get total => _plays.length;

  /// Plays of songs that are no longer on the device.
  late final int missing = _plays
      .where((p) => !_library.byPath.containsKey(p.path))
      .length;

  late final List<(Song, int)> songs = [
    for (final (path, count) in ranked(_plays.map((p) => p.path)))
      if (_library.byPath[path] case final song?) (song, count),
  ];

  late final List<(String, int)> artists = ranked([
    for (final p in _plays) ?_library.byPath[p.path]?.artist,
  ]);

  /// The days of a month, the months of a year, or the years.
  late final List<RecordBar> bars = switch ((period.year, period.month)) {
    (final year?, final month?) => _bars(
      1,
      DateTime(year, month + 1, 0).day,
      unit: '日',
      of: (at) => at.day,
    ),
    (final year?, null) => _bars(
      1,
      12,
      unit: '月',
      of: (at) => at.month,
      period: (month) => Period(year, month),
    ),
    (null, _) when _plays.isEmpty => const [],
    (null, _) => _bars(
      _years.reduce((a, b) => a < b ? a : b),
      _years.reduce((a, b) => a > b ? a : b),
      unit: '年',
      of: (at) => at.year,
      period: Period.new,
    ),
  };

  Iterable<int> get _years => _plays.map((p) => p.at.year);

  List<RecordBar> _bars(
    int first,
    int last, {
    required String unit,
    required int Function(DateTime) of,
    Period Function(int)? period,
  }) {
    final counts = List.filled(last - first + 1, 0);
    for (final p in _plays) {
      counts[of(p.at) - first]++;
    }
    return [
      for (final (i, count) in counts.indexed)
        (
          label: '${first + i}',
          unit: unit,
          count: count,
          period: period?.call(first + i),
        ),
    ];
  }
}
