import 'dart:async';

import 'package:flutter/widgets.dart';

/// STAND-IN for the shared focus rescue, for every list of Things.
///
/// Keeps the keyboard on a list when the row that had the focus is taken away (deleted or moved elsewhere). The same
/// control of a neighbouring row takes the focus, or [onNone] is called when there is no such control.
///
/// Each row stands in a [RowFocusRow]. Keep this widget in the page when the list is empty too.
class RowFocus extends StatefulWidget {
  const RowFocus({super.key, required this.rows, required this.onNone, this.toFirst = false, required this.child});

  /// The ids of the rows, from top to bottom.
  final List<String> rows;
  final VoidCallback onNone;

  /// The neighbour's first control takes the focus, whatever had it: for a list where the same key pressed once more
  /// would do harm.
  final bool toFirst;
  final Widget child;

  @override
  State<RowFocus> createState() => RowFocusState();
}

class RowFocusState extends State<RowFocus> {
  final _rows = <FocusNode, String>{};

  /// The row that has the focus, and which of its controls.
  (String, int)? _last;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_onFocus);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_onFocus);
    super.dispose();
  }

  void _onFocus() {
    final focused = FocusManager.instance.primaryFocus;
    for (final around in focused?.ancestors ?? const <FocusNode>[]) {
      if (_rows[around] case final row?) {
        _last = (row, around.traversalDescendants.toList().indexOf(focused!));
        return;
      }
    }
    // A real move away. When the row itself went, it is not in the list any more, and what it was still counts.
    if (_rows.containsValue(_last?.$1)) _last = null;
  }

  @override
  void didUpdateWidget(RowFocus oldWidget) {
    super.didUpdateWidget(oldWidget);
    final last = _last;
    if (last == null || widget.rows.contains(last.$1)) return;
    _last = null;
    final at = oldWidget.rows.indexOf(last.$1);
    final near = at < 0
        ? const <String>[]
        : [...oldWidget.rows.skip(at + 1), ...oldWidget.rows.take(at).toList().reversed];
    final neighbour = near.where(widget.rows.contains).firstOrNull;
    // After the control that went away has handed the focus to the page.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => scheduleMicrotask(() {
        if (mounted && !focusRow(neighbour, control: widget.toFirst ? 0 : last.$2)) widget.onNone();
      }),
    );
  }

  /// Gives the focus to a control of a row: the first one unless [control] says another. Answers whether it is there.
  bool focusRow(String? id, {int control = 0}) {
    final target = control < 0 ? null : _nodeOf(id)?.traversalDescendants.elementAtOrNull(control);
    target?.requestFocus();
    return target != null;
  }

  /// Where a row is, to scroll to it.
  BuildContext? contextOf(String id) => _nodeOf(id)?.context;

  FocusNode? _nodeOf(String? id) => _rows.entries.where((entry) => entry.value == id).firstOrNull?.key;

  @override
  Widget build(BuildContext context) => widget.child;
}

/// One row of a [RowFocus].
class RowFocusRow extends StatefulWidget {
  const RowFocusRow({super.key, required this.id, required this.child});

  final String id;
  final Widget child;

  @override
  State<RowFocusRow> createState() => _RowFocusRowState();
}

class _RowFocusRowState extends State<RowFocusRow> {
  final _node = FocusNode(debugLabel: 'row', canRequestFocus: false, skipTraversal: true);
  RowFocusState? _list;

  @override
  void initState() {
    super.initState();
    _list = context.findAncestorStateOfType<RowFocusState>();
    _list?._rows[_node] = widget.id;
  }

  @override
  void dispose() {
    _list?._rows.remove(_node);
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(focusNode: _node, includeSemantics: false, child: widget.child);
}
