import 'dart:io';

import 'package:app_kit/app_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final _counterProvider = AsyncNotifierProvider<_Counter, int>(_Counter.new);

class _Counter extends DocumentNotifier<int> {
  @override
  String get documentName => 'counter.json';
  @override
  int get initialValue => 0;
  @override
  int decode(Object? json) => json! as int;
  @override
  Object? encode(int value) => value;

  Future<void> increment() => mutate((n) => n + 1);
}

ProviderContainer _container(MemoryDocumentStore store) =>
    ProviderContainer.test(
      retry: (_, _) => null,
      overrides: [documentStoreProvider.overrideWith((ref) async => store)],
    );

void main() {
  group('DocumentNotifier', () {
    test('同時に変更しても、すべて反映して保存する', () async {
      final store = MemoryDocumentStore();
      final counter = _container(store).read(_counterProvider.notifier);
      await Future.wait([for (var i = 0; i < 5; i++) counter.increment()]);
      expect(store.documents['counter.json'], '5');
    });

    test('読めない記録には上書きしない', () async {
      final store = MemoryDocumentStore()
        ..documents['counter.json'] = '{broken';
      final counter = _container(store).read(_counterProvider.notifier);
      await expectLater(counter.increment(), throwsFormatException);
      expect(store.documents['counter.json'], '{broken');
    });

    test('置き換えは、読めない記録にもでき、元の内容に戻せる', () async {
      final store = MemoryDocumentStore();
      final container = _container(store);
      final counter = container.read(_counterProvider.notifier);
      await counter.replaceRaw('{broken');
      await expectLater(counter.increment(), throwsFormatException);
      await counter.replace(7);
      await counter.increment();
      expect(await container.read(_counterProvider.future), 8);
      await counter.replaceRaw(null);
      expect(store.documents, isEmpty);
      expect(await container.read(_counterProvider.future), 0);
    });

    test('保存に失敗したら値を変えず、次の変更は受け付ける', () async {
      final store = MemoryDocumentStore()..failWrites = true;
      final container = _container(store);
      final counter = container.read(_counterProvider.notifier);
      await expectLater(counter.increment(), throwsException);
      expect(await container.read(_counterProvider.future), 0);
      store.failWrites = false;
      await counter.increment();
      expect(await container.read(_counterProvider.future), 1);
    });
  });

  test('FileDocumentStoreは途中で切れた行のあとにも追記できる', () async {
    final folder = await Directory.systemTemp.createTemp('app_kit');
    addTearDown(() => folder.delete(recursive: true));
    final store = FileDocumentStore(folder);
    await store.append('log', '{"n":1}');
    await File('${folder.path}/log').writeAsString('{"n":', mode: .append);
    await store.append('log', '{"n":2}');
    final records = decodeJsonLines(await store.read('log'));
    expect(records.map((r) => r['n']), [1, 2]);
    expect(await store.names(), ['log']);
  });
}
