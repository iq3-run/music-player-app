import 'dart:convert';

import 'package:app_kit/app_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef Play = ({String path, DateTime at});

@immutable
class PlayHistory {
  const new([this.plays = const []]);

  /// Oldest first.
  final List<Play> plays;

  /// Paths without repeats, the latest first.
  List<String> get recent => {for (final p in plays.reversed) p.path}.toList();

  Map<String, int> get counts {
    final counts = <String, int>{};
    for (final p in plays) {
      counts[p.path] = (counts[p.path] ?? 0) + 1;
    }
    return counts;
  }

  /// Paths, the most played first.
  List<String> get mostPlayed {
    final counts = this.counts;
    // Among equals, the one played last.
    final paths = recent;
    final rank = {for (final (i, p) in paths.indexed) p: i};
    return paths..sort((a, b) {
      final byCount = counts[b]!.compareTo(counts[a]!);
      return byCount != 0 ? byCount : rank[a]!.compareTo(rank[b]!);
    });
  }
}

final playHistoryProvider =
    AsyncNotifierProvider<PlayHistoryController, PlayHistory>(
      PlayHistoryController.new,
    );

const _document = 'plays.jsonl';

class PlayHistoryController extends AsyncNotifier<PlayHistory> {
  final _queue = SerialQueue();

  @override
  Future<PlayHistory> build() async {
    final store = await ref.watch(documentStoreProvider.future);
    return PlayHistory([
      for (final r in decodeJsonLines(await store.read(_document)))
        (
          path: r['path'] as String,
          at: DateTime.fromMillisecondsSinceEpoch(r['at'] as int),
        ),
    ]);
  }

  Future<void> add(String path) => _queue.add(() async {
    final history = await future;
    final at = ref.read(clockProvider)();
    final store = await ref.read(documentStoreProvider.future);
    await store.append(
      _document,
      jsonEncode({'path': path, 'at': at.millisecondsSinceEpoch}),
    );
    if (ref.mounted) {
      state = AsyncData(PlayHistory([...history.plays, (path: path, at: at)]));
    }
  });
}
