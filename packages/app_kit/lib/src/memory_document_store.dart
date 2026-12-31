import 'package:app_kit/src/document_store.dart';

/// For tests and previews.
class MemoryDocumentStore implements DocumentStore {
  final Map<String, String> documents = {};
  bool failWrites = false;

  void _check() {
    if (failWrites) throw Exception('disk full');
  }

  @override
  Future<List<String>> names() async => documents.keys.toList();

  @override
  Future<String?> read(String name) async => documents[name];

  @override
  Future<void> write(String name, String content) async {
    _check();
    documents[name] = content;
  }

  @override
  Future<void> append(String name, String line) async {
    _check();
    documents[name] = '${documents[name] ?? ''}\n$line\n';
  }

  @override
  Future<void> delete(String name) async {
    _check();
    documents.remove(name);
  }
}
