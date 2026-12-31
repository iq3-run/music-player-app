/// Runs asynchronous work one piece at a time, in the order it was added.
class SerialQueue {
  Future<void> _last = Future.value();

  Future<T> add<T>(Future<T> Function() work) {
    final result = _last.then((_) => work());
    // The caller gets the error; the queue itself must survive it.
    _last = result.then((_) {}, onError: (_) {});
    return result;
  }
}
