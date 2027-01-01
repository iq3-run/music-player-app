import 'package:app_kit/app_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_player/features/library/library_controller.dart';
import 'package:music_player/features/playback/playback_controller.dart';
import 'package:music_player/features/playlists/playlists_controller.dart';
import 'package:music_player/features/sound/profiles.dart';
import 'package:music_player/features/sound/profiles_controller.dart';

final _playingTargetsProvider = Provider<List<SoundTarget>>(
  (ref) => soundTargets(
    ref.watch(playbackProvider.select((s) => s.queue.current)),
    library: ref.watch(libraryProvider).value,
    playlists: ref.watch(playlistsProvider).value,
  ),
);

/// Changes the setting of [only], or of whatever the playing song takes it
/// from.
class ProfilesSheet<T> extends ConsumerStatefulWidget {
  const new({
    required this.provider,
    required this.title,
    required this.editor,
    this.only,
    super.key,
  });

  final AsyncNotifierProvider<ProfilesController<T>, Profiles<T>> provider;
  final String title;
  final List<Widget> Function(T value, ValueChanged<T> onChanged) editor;
  final SoundTarget? only;

  @override
  ConsumerState<ProfilesSheet<T>> createState() => _ProfilesSheetState<T>();
}

class _ProfilesSheetState<T> extends ConsumerState<ProfilesSheet<T>> {
  /// Kept as a type: the next song brings targets of its own.
  Type? _chosen;

  @override
  Widget build(BuildContext context) => AsyncBody(
    value: ref.watch(widget.provider),
    builder: (profiles) {
      final only = widget.only;
      final targets = only == null
          ? ref.watch(_playingTargetsProvider)
          : [only, const GeneralTarget()];
      final (active, _) = profiles.resolve(targets);
      final target =
          only ??
          targets.where((t) => t.runtimeType == _chosen).firstOrNull ??
          targets.firstWhere((t) => t.runtimeType == active.runtimeType);
      final own = profiles.of(target);
      // Starts from what is used without an own setting.
      final (_, value) = profiles.resolve(
        targets.sublist(targets.indexOf(target)),
      );
      final messenger = ScaffoldMessenger.of(context);
      Future<void> put(T? value) => saveWithFeedback(
        messenger,
        () => ref.read(widget.provider.notifier).put(target, value),
      );

      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Text(widget.title, style: Theme.of(context).textTheme.titleMedium),
          if (only == null && targets.length > 1)
            Wrap(
              spacing: 8,
              children: [
                for (final t in targets)
                  ChoiceChip(
                    label: Text(
                      t is! GeneralTarget && profiles.of(t) != null
                          ? '${t.label}（設定あり）'
                          : t.label,
                    ),
                    selected: t == target,
                    onSelected: (_) => setState(() => _chosen = t.runtimeType),
                  ),
              ],
            ),
          Text(switch ((target, own)) {
            (GeneralTarget(), _) => '個別の設定がない曲に使います。',
            (_, null) => 'まだ設定がありません。下で変えると、${target.label}だけの設定になります。',
            _ => '${target.label}だけの設定です。',
          }),
          if (only == null &&
              targets.indexOf(target) >
                  targets.indexWhere(
                    (t) => t.runtimeType == active.runtimeType,
                  ))
            Text('今は「${active.label}」の設定で再生しています。'),
          ...widget.editor(value, put),
          if (own != null && target is! GeneralTarget)
            OutlinedButton(
              onPressed: () => put(null),
              child: Text('${target.label}の設定を消す'),
            ),
        ],
      );
    },
  );
}
