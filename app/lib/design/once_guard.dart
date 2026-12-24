import 'package:flutter/foundation.dart';

/// One press, one request. Keep one for each thing that can be sent, and give [busy] to the control:
///
/// ```dart
/// final _save = OnceGuard();
/// ListenableBuilder(
///   listenable: _save,
///   builder: (context, _) => ArcadeButton(
///     id: 'save',
///     label: 'Save',
///     busy: _save.busy,
///     onPressed: () => unawaited(_save.run(() => repository.save(task))),
///   ),
/// );
/// ```
///
/// A second press can arrive before the next frame, when the control does not show busy yet. [run] marks itself busy
/// before it calls the work, so the second call does nothing.
class OnceGuard extends ChangeNotifier {
  bool _busy = false;
  bool _disposed = false;

  /// True from the press until the work has ended, well or not.
  bool get busy => _busy;

  /// Runs [work] and answers true, or answers false at once when an earlier one has not ended. An error of [work] goes
  /// to the caller.
  Future<bool> run(Future<void> Function() work) async {
    if (_busy) return false;
    _set(true);
    try {
      await work();
    } finally {
      _set(false);
    }
    return true;
  }

  void _set(bool busy) {
    _busy = busy;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
