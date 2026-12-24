import 'dart:async';

import 'package:flutter/widgets.dart';

/// STAND-IN for the shared focus rescue.
///
/// The focus of the names in a list. When the row that has the focus leaves, the name of its neighbour takes it, or
/// [fallback] when no row is left. Never a count key: the next press would change another item.
class RowFocus {
  RowFocus({required this.fallback});

  final FocusNode Function() fallback;
  final _names = <String, FocusNode>{};
  final _rows = <String, FocusNode>{};

  FocusNode name(String id) => _names[id] ??= FocusNode(debugLabel: 'name of $id');

  /// Goes around the row, so that it is known when one of its keys has the focus.
  Widget row(String id, {required Widget child}) => Focus(
    focusNode: _rows[id] ??= FocusNode(debugLabel: 'row of $id', skipTraversal: true, canRequestFocus: false),
    includeSemantics: false,
    canRequestFocus: false,
    child: child,
  );

  /// Call it when the list has changed, before the rows are built again.
  void changed(List<String> before, List<String> now) {
    final left = before.where((id) => !now.contains(id)).toList();
    final had = left.where((id) => _rows[id]?.hasFocus ?? false).firstOrNull;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // After the page, which takes the focus of a control that goes away.
      if (had != null) {
        final at = before.indexOf(had);
        final next = [...before.skip(at + 1), ...before.take(at).toList().reversed].where(now.contains).firstOrNull;
        scheduleMicrotask(() => (next == null ? fallback() : name(next)).requestFocus());
      }
      for (final id in left) {
        _names.remove(id)?.dispose();
        _rows.remove(id)?.dispose();
      }
    });
  }

  void dispose() {
    for (final node in [..._names.values, ..._rows.values]) {
      node.dispose();
    }
  }
}
