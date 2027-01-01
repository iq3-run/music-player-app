import 'package:app_kit/app_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:music_player/features/library/library.dart';
import 'package:music_player/features/sound/equalizer.dart';

/// How loud songs are made. Louder leaves less room to raise quiet songs.
enum LoudnessTarget {
  quiet('控えめ', -18),
  standard('標準', -14),
  loud('大きめ', -11);

  new(this.label, this.lufs);
  final String label;
  final double lufs;
}

/// Which songs are made equally loud.
enum LevelingUnit {
  auto('自動', 'アルバムを順番に聴いているときはアルバムごと、それ以外は曲ごとに揃えます。'),
  song('曲ごと', 'どの曲も同じくらいの大きさにします。'),
  album('アルバムごと', 'いつも、アルバムの中での曲どうしの大きさの差を残します。');

  new(this.label, this.description);
  final String label;
  final String description;
}

@immutable
class Settings {
  const new({
    this.levelVolume = true,
    this.levelingUnit = LevelingUnit.auto,
    this.target = LoudnessTarget.standard,
    this.order = SongOrder.title,
    this.crossfade = Duration.zero,
    this.androidAuto = false,
    this.equalizerPresets = const [],
  });

  factory fromJson(Map<String, dynamic> json) => Settings(
    levelVolume: json['levelVolume'] as bool,
    levelingUnit: switch (json['levelingUnit']) {
      // Saved by an older version.
      null => LevelingUnit.auto,
      final unit => LevelingUnit.values.byName(unit as String),
    },
    target: LoudnessTarget.values.byName(json['target'] as String),
    order: SongOrder.values.byName(json['order'] as String),
    crossfade: Duration(seconds: json['crossfadeSeconds'] as int? ?? 0),
    androidAuto: json['androidAuto'] as bool? ?? false,
    equalizerPresets: [
      for (final p in json['equalizerPresets'] as List? ?? const [])
        if (p case {'name': final String name, 'gains': final List<dynamic> g})
          (name: name, gains: g.cast<int>().toList()),
    ],
  );

  final bool levelVolume;
  final LevelingUnit levelingUnit;
  final LoudnessTarget target;
  final SongOrder order;

  /// For how long songs overlap; zero if they don't.
  final Duration crossfade;

  /// Whether the car may list the music. Every app on the device can then read
  /// the lists, so this is for the user to decide.
  final bool androidAuto;

  /// Made by the user.
  final List<EqualizerPreset> equalizerPresets;

  Map<String, Object?> toJson() => {
    'levelVolume': levelVolume,
    'levelingUnit': levelingUnit.name,
    'target': target.name,
    'order': order.name,
    'crossfadeSeconds': crossfade.inSeconds,
    'androidAuto': androidAuto,
    'equalizerPresets': [
      for (final p in equalizerPresets) {'name': p.name, 'gains': p.gains},
    ],
  };

  Settings copyWith({
    bool? levelVolume,
    LevelingUnit? levelingUnit,
    LoudnessTarget? target,
    SongOrder? order,
    Duration? crossfade,
    bool? androidAuto,
    List<EqualizerPreset>? equalizerPresets,
  }) => Settings(
    levelVolume: levelVolume ?? this.levelVolume,
    levelingUnit: levelingUnit ?? this.levelingUnit,
    target: target ?? this.target,
    order: order ?? this.order,
    crossfade: crossfade ?? this.crossfade,
    androidAuto: androidAuto ?? this.androidAuto,
    equalizerPresets: equalizerPresets ?? this.equalizerPresets,
  );
}

final settingsProvider = AsyncNotifierProvider<SettingsController, Settings>(
  SettingsController.new,
);

class SettingsController extends DocumentNotifier<Settings> {
  @override
  String get documentName => 'settings.json';

  @override
  Settings get initialValue => const Settings();

  @override
  Settings decode(Object? json) =>
      Settings.fromJson(json! as Map<String, dynamic>);

  @override
  Object? encode(Settings value) => value.toJson();

  Future<void> edit(Settings Function(Settings) change) => mutate(change);
}
