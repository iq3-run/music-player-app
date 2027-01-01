import 'dart:convert';

import 'package:app_kit/app_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:music_player/features/sound/profiles_controller.dart';
import 'package:music_player/features/sound/sound.dart';

final soundProvider = AsyncNotifierProvider<SoundController, SoundProfiles>(
  SoundController.new,
);

class SoundController extends ProfilesController<Sound> {
  @override
  String get documentName => 'sound.json';

  @override
  SoundProfiles get initialValue => const SoundProfiles(general: Sound());

  @override
  SoundProfiles decode(Object? json) =>
      SoundProfiles.fromJson(json! as Map<String, dynamic>, Sound.fromJson);

  @override
  Object? encode(SoundProfiles value) => value.toJson((s) => s.toJson());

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
      await store.write(documentName, jsonEncode(encode(profiles)));
    } on Object catch (e) {
      debugPrint('The old sound was lost: $e');
    }
  }
}
