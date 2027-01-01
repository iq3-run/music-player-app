import 'dart:async';

import 'package:flutter/foundation.dart';

/// Applies values one at a time, so that the last one always wins. Values that
/// were replaced while another was being applied are skipped.
class LatestOnly<T> {
  new(this._apply);

  final Future<void> Function(T) _apply;
  (T,)? _next;
  bool _running = false;

  void add(T value) {
    _next = (value,);
    if (!_running) unawaited(_run());
  }

  Future<void> _run() async {
    _running = true;
    for (var next = _next; next != null; next = _next) {
      _next = null;
      try {
        await _apply(next.$1);
      } on Object catch (e) {
        debugPrint('Not applied: $e');
      }
    }
    _running = false;
  }
}
