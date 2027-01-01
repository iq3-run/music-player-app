import 'package:meta/meta.dart';

/// The time is null if the lyrics don't tell when the line is sung.
typedef LyricLine = ({Duration? time, String text});

/// The words of a song, with or without times.
@immutable
class Lyrics {
  const new(this.lines);

  /// Reads the LRC format, and takes anything else as plain text.
  factory parse(String source) {
    final rows = [
      for (final row in source.split(RegExp(r'\r\n|\r|\n'))) row.trim(),
    ];
    if (!rows.any(_time.hasMatch)) {
      return Lyrics([
        for (final row in rows.join('\n').trim().split('\n'))
          (time: null, text: row),
      ]);
    }
    var offset = Duration.zero;
    final texts = <Duration, List<String>>{};
    // Lines without a time go along with the one before.
    var latest = const [Duration.zero];
    for (final row in rows) {
      if (_tag.firstMatch(row) case final tag?) {
        if (tag[1]!.toLowerCase() == 'offset') {
          offset = Duration(milliseconds: int.tryParse(tag[2]!.trim()) ?? 0);
        }
        continue;
      }
      var text = row;
      final times = <Duration>[];
      for (
        var match = _time.firstMatch(text);
        match != null;
        match = _time.firstMatch(text)
      ) {
        times.add(_duration(match));
        text = text.substring(match.end).trimLeft();
      }
      text = text.replaceAll(_wordTime, '').trim();
      if (times.isNotEmpty) {
        latest = times;
      } else if (text.isEmpty) {
        continue;
      }
      for (final time in latest) {
        (texts[time] ??= []).add(text);
      }
    }
    final times = texts.keys.toList()..sort();
    return Lyrics([
      for (final time in times)
        (
          // A positive offset shows the lyrics earlier.
          time: time < offset ? Duration.zero : time - offset,
          text: texts[time]!.where((t) => t.isNotEmpty).join('\n'),
        ),
    ]);
  }

  /// In the order they are sung. An empty text is a pause.
  final List<LyricLine> lines;

  bool get isTimed => lines.isNotEmpty && lines.first.time != null;

  /// The line sung at [position]; -1 before the first one, or without times.
  int indexAt(Duration position) =>
      isTimed ? lines.lastIndexWhere((line) => line.time! <= position) : -1;

  /// At the start of a row: `[1:23]`, `[01:23.4]`, `[01:23.456]`.
  static final _time = RegExp(r'^\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]');
  static final _wordTime = RegExp(r'<\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?>');

  /// e.g. `[ar:Name]`.
  static final _tag = RegExp(r'^\[([A-Za-z#]+):(.*)\]$');

  static Duration _duration(RegExpMatch match) => Duration(
    minutes: int.parse(match[1]!),
    seconds: int.parse(match[2]!),
    milliseconds: int.parse((match[3] ?? '').padRight(3, '0')),
  );
}
