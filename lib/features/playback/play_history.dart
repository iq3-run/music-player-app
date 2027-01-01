import 'dart:convert';

import 'package:app_kit/app_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:music_player/features/moved_songs/moves.dart';

typedef Play = ({String path, DateTime at});

Play playFromJson(Map<String, dynamic> json) => (
  path: json['path'] as String,
  at: DateTime.fromMillisecondsSinceEpoch(json['at'] as int),
);

Map<String, Object?> playToJson(Play play) => {
  'path': play.path,
  'at': play.at.millisecondsSinceEpoch,
};

@immutable
class PlayHistory {
  const new([this.plays = const []]);

  /// Oldest first.
  final List<Play> plays;

  /// Paths without repeats, the latest first.
  List<String> get recent => {for (final p in plays.reversed) p.path}.toList();

  /// Paths, the most played first.
  List<String> get mostPlayed => [
    for (final (path, _) in ranked(plays.map((p) => p.path))) path,
  ];
}

/// How often each of [names] is there, the most frequent first. Among equals,
/// the one that came last.
List<(String, int)> ranked(Iterable<String> names) {
  final counts = <String, int>{};
  final lastAt = <String, int>{};
  for (final (i, name) in names.indexed) {
    counts[name] = (counts[name] ?? 0) + 1;
    lastAt[name] = i;
  }
  return [for (final MapEntry(:key, :value) in counts.entries) (key, value)]
    ..sort((a, b) {
      final byCount = b.$2.compareTo(a.$2);
      return byCount != 0 ? byCount : lastAt[b.$1]!.compareTo(lastAt[a.$1]!);
    });
}

final playHistoryProvider =
    AsyncNotifierProvider<PlayHistoryController, PlayHistory>(
      PlayHistoryController.new,
    );

const playHistoryDocument = 'plays.jsonl';

class PlayHistoryController extends AsyncNotifier<PlayHistory> {
  final _queue = SerialQueue();

  @override
  Future<PlayHistory> build() async {
    final store = await ref.watch(documentStoreProvider.future);
    return _decode(await store.read(playHistoryDocument));
  }

  static PlayHistory _decode(String? content) =>
      PlayHistory([...decodeJsonLines(content).map(playFromJson)]);

  static String _encode(Iterable<Play> plays) =>
      [for (final p in plays) '${jsonEncode(playToJson(p))}\n'].join();

  /// Also works if the history can't be read.
  Future<void> replace(PlayHistory history) =>
      replaceRaw(_encode(history.plays));

  /// Puts back what the document said before; null if there was none.
  Future<void> replaceRaw(String? content) => _queue.add(() async {
    try {
      await future;
    } on Object {
      // Its end still has to be waited for, or it would win.
    }
    final store = await ref.read(documentStoreProvider.future);
    await (content == null
        ? store.delete(playHistoryDocument)
        : store.write(playHistoryDocument, content));
    final history = await AsyncValue.guard(() async => _decode(content));
    if (ref.mounted) state = history;
  });

  Future<void> relink(List<Move> moves) => _queue.add(() async {
    final paths = {for (final m in moves) m.from.path: m.to.path};
    final history = await future;
    if (!history.plays.any((p) => paths.containsKey(p.path))) return;
    final plays = [
      for (final p in history.plays) (path: paths[p.path] ?? p.path, at: p.at),
    ];
    final store = await ref.read(documentStoreProvider.future);
    await store.write(playHistoryDocument, _encode(plays));
    if (ref.mounted) state = AsyncData(PlayHistory(plays));
  });

  Future<void> add(String path) => _queue.add(() async {
    final history = await future;
    final at = ref.read(clockProvider)();
    final store = await ref.read(documentStoreProvider.future);
    await store.append(
      playHistoryDocument,
      jsonEncode(playToJson((path: path, at: at))),
    );
    if (ref.mounted) {
      state = AsyncData(PlayHistory([...history.plays, (path: path, at: at)]));
    }
  });
}
