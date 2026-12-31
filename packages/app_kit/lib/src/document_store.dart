import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

/// The folder's name inside the app's private storage. Fixed for good: changing
/// it leaves everything saved so far behind.
final documentFolderProvider = Provider<String>((ref) => 'documents');

final documentStoreProvider = FutureProvider<DocumentStore>((ref) async {
  final folder = ref.watch(documentFolderProvider);
  final support = await getApplicationSupportDirectory();
  return FileDocumentStore(
    await Directory('${support.path}/$folder').create(recursive: true),
  );
});

/// Named text documents in the app's private storage.
abstract interface class DocumentStore {
  Future<List<String>> names();

  /// Null if there is no such document.
  Future<String?> read(String name);

  /// Replaces the document; a crash leaves either the old or the new content.
  Future<void> write(String name, String content);

  /// Adds [line] without touching what is already there. Readers must skip
  /// empty lines, and a line cut short by a crash.
  Future<void> append(String name, String line);

  Future<void> delete(String name);
}

class FileDocumentStore implements DocumentStore {
  new(this._folder);

  final Directory _folder;

  static const _temporary = '.tmp';

  File _file(String name) => File('${_folder.path}/$name');

  @override
  Future<List<String>> names() async => [
    await for (final entry in _folder.list())
      if (entry is File && !entry.path.endsWith(_temporary))
        entry.uri.pathSegments.last,
  ];

  @override
  Future<String?> read(String name) async {
    final file = _file(name);
    return file.existsSync() ? await file.readAsString() : null;
  }

  @override
  Future<void> write(String name, String content) async {
    final temporary = _file('$name$_temporary');
    await temporary.writeAsString(content, flush: true);
    await temporary.rename(_file(name).path);
  }

  @override
  Future<void> append(String name, String line) async {
    // The leading break ends a line that an earlier crash may have cut short.
    await _file(name)
        .writeAsString('\n$line\n', mode: FileMode.append, flush: true);
  }

  @override
  Future<void> delete(String name) async {
    final file = _file(name);
    if (file.existsSync()) await file.delete();
  }
}
