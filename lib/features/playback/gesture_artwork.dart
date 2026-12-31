import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_player/core/format.dart';
import 'package:music_player/features/library/artwork.dart';
import 'package:music_player/features/library/library_controller.dart';
import 'package:music_player/features/playback/playback_controller.dart';
import 'package:song_audio/song_audio.dart';

const _step = Duration(seconds: 10);

/// A swipe over the whole width moves this far through the song.
const _fullSwipe = Duration(seconds: 90);

/// The cover picture as a control: double tap on a side to jump, swipe
/// sideways to seek, up and down for the volume.
class GestureArtwork extends ConsumerStatefulWidget {
  const new(this.song, {super.key});

  final Song song;

  @override
  ConsumerState<GestureArtwork> createState() => _GestureArtworkState();
}

class _GestureArtworkState extends ConsumerState<GestureArtwork> {
  (IconData, String)? _hint;
  Timer? _hiding;
  bool _tappedRight = false;
  Duration _seekFrom = Duration.zero;
  Duration _seekTo = Duration.zero;

  /// Null until the device has told.
  double? _volume;

  @override
  void dispose() {
    _hiding?.cancel();
    super.dispose();
  }

  void _show(IconData icon, String text) {
    _hiding?.cancel();
    _hiding = Timer(const Duration(milliseconds: 900), () {
      setState(() => _hint = null);
    });
    setState(() => _hint = (icon, text));
  }

  void _jump() {
    unawaited(
      ref.read(playbackProvider.notifier).seekBy(_tappedRight ? _step : -_step),
    );
    _tappedRight
        ? _show(Icons.forward_10, '10秒進む')
        : _show(Icons.replay_10, '10秒戻る');
  }

  void _startSeek() =>
      _seekFrom = _seekTo = ref.read(songPlayerProvider).position;

  void _dragSeek(double share) {
    final target = _seekTo + _fullSwipe * share;
    final end = widget.song.duration;
    _seekTo = target < Duration.zero
        ? Duration.zero
        : (target > end ? end : target);
    final change = (_seekTo - _seekFrom).inSeconds;
    _show(
      change < 0 ? Icons.fast_rewind : Icons.fast_forward,
      '${formatClock(_seekTo)}（${change < 0 ? '' : '+'}$change秒）',
    );
  }

  Future<void> _startVolume() async {
    _volume = null;
    try {
      final volume = await ref.read(deviceMusicProvider).volume();
      if (mounted) _volume = volume;
    } on Object catch (e) {
      debugPrint('Volume unknown: $e');
    }
  }

  void _dragVolume(double share) {
    final before = _volume;
    if (before == null) return;
    final volume = (before + share).clamp(0.0, 1.0);
    _volume = volume;
    unawaited(
      ref
          .read(deviceMusicProvider)
          .setVolume(volume)
          .catchError((Object e) => debugPrint('Volume not set: $e')),
    );
    _show(
      volume == 0 ? Icons.volume_off : Icons.volume_up,
      '音量 ${(volume * 100).round()}%',
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final hint = _hint;
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest.shortestSide;
        return Center(
          child: GestureDetector(
            onDoubleTapDown: (d) =>
                _tappedRight = d.localPosition.dx > size / 2,
            onDoubleTap: _jump,
            onHorizontalDragStart: (_) => _startSeek(),
            onHorizontalDragUpdate: (d) => _dragSeek(d.delta.dx / size),
            onHorizontalDragEnd: (_) =>
                ref.read(playbackProvider.notifier).seek(_seekTo),
            onVerticalDragStart: (_) => _startVolume(),
            onVerticalDragUpdate: (d) => _dragVolume(-d.delta.dy / size),
            child: SizedBox.square(
              dimension: size,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Artwork(widget.song, radius: 16),
                  if (hint != null)
                    Center(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.inverseSurface.withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 12,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 8,
                            children: [
                              Icon(hint.$1, color: colors.onInverseSurface),
                              Text(
                                hint.$2,
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(color: colors.onInverseSurface),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
