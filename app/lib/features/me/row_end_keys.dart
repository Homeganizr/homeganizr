import 'package:flutter/widgets.dart';

import '../../shell/shell.dart';

/// The keys that end something, one in each row of a list ("Revoke", "End access"): one dialog at a time, and where the
/// keyboard goes when the key that had it goes away.
class RowEndKeys {
  RowEndKeys(String place, this._current) : place = FocusPlace.placeNode(place);

  /// Holds the keyboard when no key is left.
  final FocusNode place;

  /// The rows that have a key now, in their order.
  final List<String> Function() _current;

  /// The keys, by row.
  final _keys = <String, FocusNode>{};

  /// The row whose dialog is open.
  String? _asking;

  /// The row that lost its key while the keyboard was on it or its dialog was open, and the rows that had a key then.
  ({String id, List<String> order})? _lost;

  FocusNode node(String id) => _keys[id] ??= FocusNode(debugLabel: 'end');

  void dispose() {
    place.dispose();
    for (final node in _keys.values) {
      node.dispose();
    }
  }

  /// Call it when the list changes, with the rows that had a key [before].
  void changed(List<String> before) {
    final left = _current().toSet();
    for (final id in before) {
      final node = _keys[id];
      final hadKeyboard = node != null && node.enclosingScope?.focusedChild == node;
      if (!left.contains(id) && (hadKeyboard || _asking == id)) _lost = (id: id, order: before);
    }
    moveOn();
  }

  /// The keyboard goes to the next row's key, else to the one before, else to [place].
  void moveOn() {
    final lost = _lost;
    // An open dialog has the keyboard. It is moved when the dialog has closed.
    if (lost == null || _asking != null) return;
    _lost = null;
    final left = _current().toSet();
    final next = neighboursOf(lost.order, lost.id).where(left.contains).firstOrNull;
    moveKeyboard(next == null ? place : node(next), scope: place);
  }

  /// Opens the dialog about the row [id] with [dialog], and answers what it answers. Null: another dialog is open.
  /// Call [moveOn] after it.
  Future<bool?> ask(String id, Future<bool> Function() dialog) async {
    if (_asking != null) return null;
    _asking = id;
    final done = await dialog();
    _asking = null;
    return done;
  }
}
