import 'package:flutter/foundation.dart';

/// One note for several rows or switches that save by themselves, each with its own `OnceGuard`. Only the latest request
/// may set it, so a late refusal never speaks over a newer action.
///
/// ```dart
/// final say = _note.start();
/// final outcome = await ref.read(agentWritesProvider).allow(tool, on: on);
/// if (outcome case Refused(:final words)) say(words ?? texts.notSaved);
/// ```
class SharedNote extends ChangeNotifier {
  int _latest = 0;
  bool _disposed = false;
  String? _words;

  /// What the note says, or null.
  String? get words => _words;

  /// Call it when a request goes. It takes the words away, and returns what sets them for this request.
  void Function(String words) start() {
    final number = _latest += 1;
    _set(null);
    return (words) {
      if (number == _latest && !_disposed) _set(words);
    };
  }

  void _set(String? words) {
    if (_words == words) return;
    _words = words;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
