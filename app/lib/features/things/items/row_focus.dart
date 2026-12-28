import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../shell/shell.dart';

/// Keeps the keyboard on a list when the row that had the focus is taken away (deleted or moved elsewhere). The same
/// control of a neighbouring row takes the focus. When there is none, the heading of the screen has it, as after any
/// control that goes away (`RouteChange`).
///
/// Each row stands in a [RowFocusRow]. Keep this widget in the page when the list is empty too.
class RowFocus extends StatefulWidget {
  const RowFocus({super.key, required this.rows, this.toFirst = false, this.fromEnd = false, required this.child});

  /// The ids of the rows, from top to bottom.
  final List<String> rows;

  /// The neighbour's first control takes the focus, whatever had it: for a list where the same key pressed once more
  /// would do harm.
  final bool toFirst;

  /// The controls are counted from the end of the row: for rows that do not all have the same ones at the start.
  final bool fromEnd;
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
        final controls = around.traversalDescendants.toList();
        _last = (row, (widget.fromEnd ? controls.reversed.toList() : controls).indexOf(focused!));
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
    final neighbour = neighboursOf(oldWidget.rows, last.$1).where(widget.rows.contains).firstOrNull;
    // After the control that went away has handed the focus to the page.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => scheduleMicrotask(() {
        if (mounted) _focus(neighbour, last.$2);
      }),
    );
  }

  void _focus(String? id, int control) {
    if (widget.toFirst || !widget.fromEnd) return focusRow(id, control: widget.toFirst ? 0 : control);
    final controls = _nodeOf(id)?.traversalDescendants.toList().reversed;
    if (control >= 0) controls?.elementAtOrNull(control)?.requestFocus();
  }

  /// Gives the focus to a control of a row, if it is there: the first one unless [control] says another.
  void focusRow(String? id, {int control = 0}) {
    final target = control < 0 ? null : _nodeOf(id)?.traversalDescendants.elementAtOrNull(control);
    target?.requestFocus();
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
