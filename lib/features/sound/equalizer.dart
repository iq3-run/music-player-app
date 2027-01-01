import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:music_player/features/sound/profiles.dart';

typedef EqualizerProfiles = Profiles<Equalizer>;

typedef EqualizerPreset = ({String name, List<int> gains});

const equalizerPresets = <EqualizerPreset>[
  (name: '平ら', gains: [0, 0, 0, 0, 0]),
  (name: '低音を強める', gains: [6, 4, 0, 0, 0]),
  (name: '高音を強める', gains: [0, 0, 0, 4, 6]),
  (name: '声を聞きやすく', gains: [-4, -1, 3, 4, 0]),
  (name: '小さな音量向け', gains: [5, 2, 0, 2, 4]),
];

/// How strong low and high sounds are.
@immutable
class Equalizer {
  const new({this.on = false, this.gains = const [0, 0, 0, 0, 0]});

  factory fromJson(Map<String, dynamic> json) {
    final gains = [...(json['gains'] as List).cast<int>()];
    if (gains.length != frequencies.length) throw const FormatException();
    return Equalizer(on: json['on'] as bool, gains: gains);
  }

  /// In Hz; what most devices have. Others get what lies between, so that
  /// settings mean the same everywhere.
  static const frequencies = <double>[60, 230, 910, 3600, 14000];
  static const maxGain = 10;

  /// Kept while off, to compare with and without.
  final bool on;

  /// In dB, one for each of the [frequencies].
  final List<int> gains;

  /// By how much the song could get louder in the worst case.
  int get boost => on ? gains.fold(0, max) : 0;

  /// Null if nothing changes.
  Map<double, double>? get curve => on && gains.any((g) => g != 0)
      ? {for (final (i, hz) in frequencies.indexed) hz: gains[i].toDouble()}
      : null;

  Equalizer copyWith({bool? on, List<int>? gains}) =>
      Equalizer(on: on ?? this.on, gains: gains ?? this.gains);

  Map<String, Object?> toJson() => {'on': on, 'gains': gains};

  @override
  bool operator ==(Object other) =>
      other is Equalizer && other.on == on && listEquals(other.gains, gains);

  @override
  int get hashCode => Object.hash(on, Object.hashAll(gains));
}
