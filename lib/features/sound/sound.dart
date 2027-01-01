import 'package:flutter/foundation.dart';
import 'package:music_player/features/sound/profiles.dart';

typedef SoundProfiles = Profiles<Sound>;

/// How songs are played.
@immutable
class Sound {
  const new({this.speed = 1, this.semitones = 0});

  factory fromJson(Map<String, dynamic> json) => Sound(
    speed: (json['speed'] as num).toDouble(),
    semitones: json['semitones'] as int,
  );

  final double speed;
  final int semitones;

  Sound copyWith({double? speed, int? semitones}) =>
      Sound(speed: speed ?? this.speed, semitones: semitones ?? this.semitones);

  Map<String, Object?> toJson() => {'speed': speed, 'semitones': semitones};

  @override
  bool operator ==(Object other) =>
      other is Sound && other.speed == speed && other.semitones == semitones;

  @override
  int get hashCode => Object.hash(speed, semitones);
}
