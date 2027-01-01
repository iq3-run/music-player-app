import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:music_player/features/sound/equalizer.dart';
import 'package:music_player/features/sound/profiles_controller.dart';

final equalizerProvider =
    AsyncNotifierProvider<EqualizerController, EqualizerProfiles>(
      EqualizerController.new,
    );

class EqualizerController extends ProfilesController<Equalizer> {
  @override
  String get documentName => 'equalizer.json';

  @override
  EqualizerProfiles get initialValue =>
      const EqualizerProfiles(general: Equalizer());

  @override
  EqualizerProfiles decode(Object? json) => EqualizerProfiles.fromJson(
    json! as Map<String, dynamic>,
    Equalizer.fromJson,
  );

  @override
  Object? encode(EqualizerProfiles value) => value.toJson((e) => e.toJson());
}
