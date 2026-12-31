import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_player/features/library/library_controller.dart';
import 'package:song_audio/song_audio.dart';

/// The song's cover picture, or a note if it has none. Fills its parent
/// unless [size] is given.
class Artwork extends ConsumerWidget {
  const new(this.song, {this.size, this.radius = 6, super.key});

  final Song? song;
  final double? size;
  final double radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final key = song?.artworkKey;
    final cover = key == null ? null : ref.watch(artworkProvider(key)).value;
    final fallback = ColoredBox(
      color: colors.secondaryContainer,
      child: LayoutBuilder(
        builder: (context, box) => Icon(
          Icons.music_note,
          size: box.biggest.shortestSide * 0.45,
          color: colors.onSecondaryContainer,
        ),
      ),
    );
    final pixels = size == null
        ? null
        : (size! * MediaQuery.devicePixelRatioOf(context)).round();
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: cover == null
              ? fallback
              : Image(
                  image: ResizeImage.resizeIfNeeded(
                    pixels,
                    null,
                    _image(cover),
                  ),
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => fallback,
                ),
        ),
      ),
    );
  }

  static ImageProvider _image(Uri cover) => cover.scheme == 'data'
      ? MemoryImage(cover.data!.contentAsBytes())
      : FileImage(File.fromUri(cover));
}
