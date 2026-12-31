import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef PickedFile = ({String name, Uint8List bytes});

final playlistFilesProvider = Provider<PlaylistFiles>(
  (ref) => const DevicePlaylistFiles(),
);

abstract interface class PlaylistFiles {
  /// Null if the user cancels.
  Future<PickedFile?> pick();

  /// Whether the file was saved; false if the user cancels.
  Future<bool> save(String name, Uint8List bytes);
}

class DevicePlaylistFiles implements PlaylistFiles {
  const new();

  @override
  Future<PickedFile?> pick() async {
    // Any type: Android grays out files whose type it was not told.
    final file = await FilePicker.pickFile();
    return file == null
        ? null
        : (name: file.name, bytes: await file.readAsBytes());
  }

  @override
  Future<bool> save(String name, Uint8List bytes) async =>
      await FilePicker.saveFile(fileName: name, bytes: bytes) != null;
}
