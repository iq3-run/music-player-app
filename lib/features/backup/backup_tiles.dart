import 'package:app_kit/app_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_player/features/backup/backup.dart';
import 'package:music_player/features/backup/backup_controller.dart';
import 'package:music_player/features/playlists/playlist_files.dart';

class BackupTiles extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<BackupTiles> createState() => _BackupTilesState();
}

class _BackupTilesState extends ConsumerState<BackupTiles> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() work) async {
    setState(() => _busy = true);
    try {
      await work();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    var saved = false;
    await saveWithFeedback(messenger, () async {
      final backup = await ref.read(backupProvider).create();
      final day = _day(backup.createdAt);
      saved = await ref
          .read(playlistFilesProvider)
          .save('音楽帖_$day.json', backup.write());
    }, failure: 'バックアップを保存できませんでした');
    if (saved) _show(messenger, 'バックアップを保存しました');
  }

  Future<void> _restore() async {
    final messenger = ScaffoldMessenger.of(context);
    final Backup backup;
    try {
      final file = await ref.read(playlistFilesProvider).pick();
      if (file == null) return;
      backup = Backup.read(file.bytes);
    } on BackupException catch (e) {
      return _show(messenger, e.message);
    } on Object catch (e) {
      debugPrint('Opening the backup failed: $e');
      return _show(messenger, 'ファイルを開けませんでした');
    }
    if (!mounted) return;
    final agreed = await confirm(
      context,
      title: 'バックアップを復元しますか？',
      message:
          '${_day(backup.createdAt)}のバックアップ\n'
          '・プレイリスト ${backup.playlists.all.length}個\n'
          '・お気に入り ${backup.playlists.favorites.length}曲\n'
          '・再生の記録 ${backup.history.plays.length}回\n\n'
          '今のプレイリスト、お気に入り、再生の記録、設定は、すべてこの内容に置き換わります。',
      action: '置き換える',
    );
    if (!agreed || !mounted) return;
    try {
      final (:missing, :undo) = await ref.read(backupProvider).restore(backup);
      await saveWithFeedback(
        messenger,
        () async {},
        message: missing == 0
            ? '復元しました'
            : '復元しました。この端末に見つからない$missing曲は、曲を入れると引き継ぎます。',
        undo: undo,
      );
    } on Object catch (e) {
      debugPrint('Restoring the backup failed: $e');
      _show(messenger, '復元できませんでした');
    }
  }

  static void _show(ScaffoldMessengerState messenger, String message) =>
      messenger
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(message)));

  static String _day(DateTime d) =>
      '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ListTile(
        enabled: !_busy,
        title: const Text('バックアップを保存'),
        subtitle: const Text('プレイリスト、お気に入り、再生の記録、設定を1つのファイルにします。曲のファイルは含みません。'),
        onTap: () => _run(_save),
      ),
      ListTile(
        enabled: !_busy,
        title: const Text('バックアップから復元'),
        subtitle: const Text('今の内容を、バックアップの内容に置き換えます。'),
        onTap: () => _run(_restore),
      ),
    ],
  );
}
