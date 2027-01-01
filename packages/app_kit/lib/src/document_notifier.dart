import 'dart:convert';

import 'package:app_kit/src/document_store.dart';
import 'package:app_kit/src/serial_queue.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Base for notifiers whose whole state is one JSON document.
///
/// Mutations run one at a time, and only publish a new state after it has
/// been written. If the document can't be read, mutations fail too: writing
/// on top of an empty value would destroy the user's records.
abstract class DocumentNotifier<T> extends AsyncNotifier<T> {
  final SerialQueue _queue = SerialQueue();

  String get documentName;

  @protected
  T get initialValue;

  @protected
  T decode(Object? json);

  @protected
  Object? encode(T value);

  @override
  Future<T> build() async {
    final store = await ref.watch(documentStoreProvider.future);
    final raw = await store.read(documentName);
    return raw == null ? initialValue : decode(jsonDecode(raw));
  }

  /// Completes with an error when loading or writing failed; `state` then
  /// still holds the last good value.
  @protected
  Future<void> mutate(T Function(T current) update) => _queue.add(() async {
    final updated = update(await future);
    final store = await ref.read(documentStoreProvider.future);
    await store.write(documentName, jsonEncode(encode(updated)));
    if (ref.mounted) state = AsyncData(updated);
  });

  /// Unlike [mutate], also works if the document can't be read. Only for when
  /// the user has agreed to lose what is there.
  Future<void> replace(T value) => replaceRaw(jsonEncode(encode(value)));

  /// Puts back what the document said before; null if there was none.
  Future<void> replaceRaw(String? content) => _queue.add(() async {
    try {
      await future;
    } on Object {
      // Its end still has to be waited for, or it would win.
    }
    final store = await ref.read(documentStoreProvider.future);
    await (content == null
        ? store.delete(documentName)
        : store.write(documentName, content));
    final value = await AsyncValue.guard(
      () async => content == null ? initialValue : decode(jsonDecode(content)),
    );
    if (ref.mounted) state = value;
  });
}

/// The records of an append-only document, oldest first. Skips lines that a
/// crash cut short.
Iterable<Map<String, dynamic>> decodeJsonLines(String? content) sync* {
  for (final line in const LineSplitter().convert(content ?? '')) {
    if (line.isEmpty) continue;
    try {
      if (jsonDecode(line) case final Map<String, dynamic> record) yield record;
    } on FormatException {
      continue;
    }
  }
}
