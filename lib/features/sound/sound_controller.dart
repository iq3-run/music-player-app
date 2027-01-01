import 'dart:convert';

import 'package:app_kit/app_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:music_player/features/moved_songs/moves.dart';
import 'package:music_player/features/sound/sound.dart';

final soundProvider = AsyncNotifierProvider<SoundController, SoundProfiles>(
  SoundController.new,
);

class SoundController extends DocumentNotifier<SoundProfiles> {
  final _writes = SerialQueue();

  @override
  String get documentName => 'sound.json';

  @override
  SoundProfiles get initialValue => const SoundProfiles();

  @override
  SoundProfiles decode(Object? json) =>
      SoundProfiles.fromJson(json! as Map<String, dynamic>);

  @override
  Object? encode(SoundProfiles value) => value.toJson();

  @override
  Future<SoundProfiles> build() async {
    final store = await ref.watch(documentStoreProvider.future);
    if (await store.read(documentName) == null) await _takeFromQueue(store);
    return await super.build();
  }

  /// Older versions kept the one sound they had along with the queue.
  Future<void> _takeFromQueue(DocumentStore store) async {
    try {
      final raw = await store.read('queue.json');
      if (raw == null) return;
      final queue = jsonDecode(raw) as Map<String, dynamic>;
      if (queue['speed'] == null) return;
      final profiles = SoundProfiles(general: Sound.fromJson(queue));
      await store.write(documentName, jsonEncode(profiles.toJson()));
    } on Object catch (e) {
      debugPrint('The old sound was lost: $e');
    }
  }

  Future<void> put(SoundTarget target, Sound? sound) =>
      _update((profiles) => profiles.put(target, sound));

  Future<void> relink(List<Move> moves) async {
    final moved = {for (final m in moves) m.from.path};
    if (!(await future).paths.any(moved.contains)) return;
    await _update((profiles) => profiles.relinked(moves));
  }

  /// Unlike [mutate], does not wait for the file: sliders and ears notice.
  Future<void> _update(SoundProfiles Function(SoundProfiles) change) async {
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
