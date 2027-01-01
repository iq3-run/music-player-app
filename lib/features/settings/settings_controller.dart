import 'package:app_kit/app_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:music_player/features/library/library.dart';

/// How loud songs are made. Louder leaves less room to raise quiet songs.
enum LoudnessTarget {
  quiet('控えめ', -18),
  standard('標準', -14),
  loud('大きめ', -11);

  new(this.label, this.lufs);
  final String label;
  final double lufs;
}

@immutable
class Settings {
  const new({
    this.levelVolume = true,
    this.target = LoudnessTarget.standard,
    this.order = SongOrder.title,
  });

  factory fromJson(Map<String, dynamic> json) => Settings(
    levelVolume: json['levelVolume'] as bool,
    target: LoudnessTarget.values.byName(json['target'] as String),
    order: SongOrder.values.byName(json['order'] as String),
  );

  final bool levelVolume;
  final LoudnessTarget target;
  final SongOrder order;

  Map<String, Object?> toJson() => {
    'levelVolume': levelVolume,
    'target': target.name,
    'order': order.name,
  };

  Settings copyWith({
    bool? levelVolume,
    LoudnessTarget? target,
    SongOrder? order,
  }) => Settings(
    levelVolume: levelVolume ?? this.levelVolume,
    target: target ?? this.target,
    order: order ?? this.order,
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
