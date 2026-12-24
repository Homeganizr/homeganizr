import 'package:flutter/foundation.dart';

/// What lies open over a screen or a dialog without a route of its own, such as the list of a select. The system's way
/// back closes the last of them, and only then what lies below.
///
/// A route tells everything in it of one press of the back key, so the screen and the dialog ask here first.
abstract final class OpenLists {
  static final _open = <VoidCallback>[];

  /// Tells how to close a list that has just opened.
  static void add(VoidCallback close) => _open.add(close);

  /// The list has closed.
  static void remove(VoidCallback close) => _open.remove(close);

  /// Closes the last one. False when none is open.
  static bool closeLast() {
    if (_open.isEmpty) return false;
    _open.removeLast()();
    return true;
  }
}
