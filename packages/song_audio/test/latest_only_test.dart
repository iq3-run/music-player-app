import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:song_audio/src/latest_only.dart';

void main() {
  late List<String> started;
  late List<Completer<void>> steps;
  late LatestOnly<String> latest;

  setUp(() {
    started = [];
    steps = [];
    latest = LatestOnly((value) {
      started.add(value);
      steps.add(Completer());
      return steps.last.future;
    });
  });

  test('オン、オフ、オンと続けて変えても、最後のオンで終わる', () async {
    latest
      ..add('オン1')
      ..add('オフ')
      ..add('オン2');
    expect(started, ['オン1'], reason: '前の処理が終わるまで待つ');
    steps.last.complete();
    await pumpEventQueue();
    expect(started, ['オン1', 'オン2'], reason: '途中のものは飛ばす');
    steps.last.complete();
    await pumpEventQueue();
    expect(started, hasLength(2));

    latest.add('オフ');
    expect(started.last, 'オフ', reason: '終わった後は、すぐに始める');
  });

  test('失敗しても、次の値は反映する', () async {
    latest
      ..add('A')
      ..add('B');
    steps.last.completeError(Exception('device'));
    await pumpEventQueue();
    expect(started, ['A', 'B']);
  });
}
