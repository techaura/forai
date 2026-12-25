typedef ExternalUiActivityChanged = void Function(bool isActive);

class ExternalUiGuard {
  static int _depth = 0;
  static int _generation = 0;

  static int get generation => _generation;

  static void invalidate() => _generation++;
  static final Set<ExternalUiActivityChanged> _listeners =
      <ExternalUiActivityChanged>{};

  static bool get isActive => _depth > 0;

  static void addListener(ExternalUiActivityChanged listener) {
    _listeners.add(listener);
  }

  static void removeListener(ExternalUiActivityChanged listener) {
    _listeners.remove(listener);
  }

  static Future<T?> run<T>(Future<T?> Function() action) async {
    final generation = _generation;
    _depth++;
    if (_depth == 1) _notify();
    T? value;
    try {
      if (generation == _generation) value = await action();
    } finally {
      _depth--;
      if (_depth == 0) _notify();
    }
    // The listener checks the elapsed time even if timers were suspended.
    return generation == _generation ? value : null;
  }

  static void _notify() {
    final active = isActive;
    for (final listener in List<ExternalUiActivityChanged>.of(_listeners)) {
      listener(active);
    }
  }
}
