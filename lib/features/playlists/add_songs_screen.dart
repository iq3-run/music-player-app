import 'dart:async';

import 'package:app_kit/app_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_player/core/format.dart';
import 'package:music_player/features/library/artwork.dart';
import 'package:music_player/features/library/library_controller.dart';
import 'package:music_player/features/playlists/playlists_controller.dart';
import 'package:music_player/features/settings/settings_controller.dart';
import 'package:song_audio/song_audio.dart';

/// Finds songs for one playlist. A tap adds a song at once; a long press
/// starts selecting several.
class AddSongsScreen extends ConsumerStatefulWidget {
  const new(this.playlistId, {super.key});

  final String playlistId;

  @override
  ConsumerState<AddSongsScreen> createState() => _AddSongsScreenState();
}

class _AddSongsScreenState extends ConsumerState<AddSongsScreen> {
  final _search = TextEditingController();

  /// Paths in the order they were chosen, which is the order they are added
  /// in. Null while not selecting. Kept when the search changes.
  Set<String>? _selected;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _toggle(String path) {
    // A message would cover the button that adds the selection.
    if (_selected == null) ScaffoldMessenger.of(context).clearSnackBars();
    setState(() {
      final selected = _selected ??= {};
      if (!selected.remove(path)) selected.add(path);
      if (selected.isEmpty) _selected = null;
    });
  }

  Future<void> _add(Iterable<String> paths, String message) async {
    final controller = ref.read(playlistsProvider.notifier);
    final before = ref.read(playlistsProvider).value?.find(widget.playlistId);
    if (before == null) return;
    final added = await saveWithFeedback(
      ScaffoldMessenger.of(context),
      () => controller.addSongs(widget.playlistId, paths),
      message: message,
      undo: () => controller.put(before),
    );
    // After a failure, the selection is still there to try again.
    if (added && mounted) setState(() => _selected = null);
  }

  @override
  Widget build(BuildContext context) {
    final playlist = ref
        .watch(playlistsProvider)
        .value
        ?.find(widget.playlistId);
    final library = ref.watch(libraryProvider).value;
    if (playlist == null || library == null) return const Scaffold();
    final order =
        ref.watch(settingsProvider).value?.order ?? const Settings().order;
    final songs = _search.text.trim().isEmpty
        ? library.ordered(order)
        : library.search(_search.text);
    final present = playlist.paths.toSet();
    final selected = _selected;
    final open = [
      for (final s in songs)
        if (!present.contains(s.path)) s.path,
    ];
    final allSelected = selected != null && selected.containsAll(open);

    return PopScope(
      canPop: selected == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) setState(() => _selected = null);
      },
      child: Scaffold(
        appBar: AppBar(
          leading: selected == null
              ? null
              : IconButton(
                  tooltip: '選択をやめる',
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => _selected = null),
                ),
          title: Text(
            selected == null
                ? '「${playlist.name}」に追加'
                : '${selected.length}曲を選択中',
          ),
          actions: [
            if (selected != null)
              IconButton(
                tooltip: '表示中の曲をすべて選択',
                icon: const Icon(Icons.select_all),
                onPressed: allSelected
                    ? null
                    : () => setState(() => selected.addAll(open)),
              ),
          ],
        ),
        // In the body, so that the button stays above the keyboard.
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: TextField(
                  controller: _search,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: '曲名、アーティスト、アルバム',
                    isDense: true,
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: '検索の文字を消す',
                            icon: const Icon(Icons.clear),
                            onPressed: () => setState(_search.clear),
                          ),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              // Always there, or the list would jump under the finger.
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  selected == null ? 'タップで追加、長押しでまとめて選べます。' : '選んだ順に追加します。',
                ),
              ),
              Expanded(
                child: songs.isEmpty
                    ? const Center(child: Text('見つかりませんでした。'))
                    : ListView.builder(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        itemCount: songs.length,
                        itemBuilder: (context, i) => _tile(
                          songs[i],
                          present: present.contains(songs[i].path),
                        ),
                      ),
              ),
              if (selected != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: FilledButton.icon(
                    onPressed: () => _add(
                      // A copy: the selection may change while saving.
                      [...selected],
                      '${selected.length}曲を追加しました',
                    ),
                    icon: const Icon(Icons.playlist_add),
                    label: Text('${selected.length}曲を追加'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tile(Song song, {required bool present}) {
    final selected = _selected;
    final chosen = selected?.contains(song.path) ?? false;
    return ListTile(
      key: ValueKey(song.path),
      contentPadding: const EdgeInsets.only(left: 16, right: 12),
      leading: Opacity(
        opacity: present ? 0.5 : 1,
        child: Artwork(song, size: 48),
      ),
      title: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        present
            ? '追加済み'
            : '${song.artist ?? 'アーティスト不明'}・${formatClock(song.duration)}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      enabled: !present,
      selected: chosen,
      onTap: () => selected == null
          ? unawaited(_add([song.path], '「${song.title}」を追加しました'))
          : _toggle(song.path),
      onLongPress: () => _toggle(song.path),
      trailing: present
          ? const SizedBox.square(dimension: 48, child: Icon(Icons.check))
          : selected == null
          ? const SizedBox.square(dimension: 48, child: Icon(Icons.add))
          : Checkbox(value: chosen, onChanged: (_) => _toggle(song.path)),
    );
  }
}
