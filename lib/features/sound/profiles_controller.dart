import 'dart:convert';

import 'package:app_kit/app_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:music_player/features/moved_songs/moves.dart';
import 'package:music_player/features/sound/profiles.dart';

abstract class ProfilesController<T> extends DocumentNotifier<Profiles<T>> {
  final _writes = SerialQueue();

  Future<void> put(SoundTarget target, T? value) =>
      _update((profiles) => profiles.put(target, value));

  Future<void> relink(List<Move> moves) async {
    final moved = {for (final m in moves) m.from.path};
    if (!(await future).paths.any(moved.contains)) return;
    await _update((profiles) => profiles.relinked(moves));
  }

  /// Unlike [mutate], does not wait for the file: sliders and ears notice.
  Future<void> _update(Profiles<T> Function(Profiles<T>) change) async {
    final before = await future;
    if (!ref.mounted) return;
    final after = change(before);
    state = AsyncData(after);
    try {
      await _writes.add(() async {
        if (!ref.mounted) return;
        final store = await ref.read(documentStoreProvider.future);
        // Always the latest, whatever was waiting.
        await store.write(documentName, jsonEncode(encode(state.requireValue)));
      });
    } on Object {
      if (ref.mounted && identical(state.value, after)) {
        state = AsyncData(before);
      }
      rethrow;
    }
  }
}
