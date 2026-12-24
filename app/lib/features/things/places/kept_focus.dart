import 'dart:async';

import 'package:flutter/widgets.dart';

/// Keeps the keyboard on a list when the row that had the focus is taken away (deleted or moved elsewhere). The same
/// control of a neighbouring row takes the focus, or [onNone] is called when there is no such control.
///
/// Each row stands in a [KeptFocusRow].
class KeptFocus extends StatefulWidget {
  const KeptFocus({super.key, required this.rows, required this.onNone, required this.child});

  /// The ids of the rows, from top to bottom.
  final List<String> rows;
  final VoidCallback onNone;
  final Widget child;

  @override
  State<KeptFocus> createState() => _KeptFocusState();
}

class _KeptFocusState extends State<KeptFocus> {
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
  void didUpdateWidget(KeptFocus old) {
    super.didUpdateWidget(old);
    final last = _last;
    if (last == null || widget.rows.contains(last.$1)) return;
    _last = null;
    final at = old.rows.indexOf(last.$1);
    final near = at < 0 ? const <String>[] : [...old.rows.skip(at + 1), ...old.rows.take(at).toList().reversed];
    final neighbour = near.where(widget.rows.contains).firstOrNull;
    // After the control that went away has handed the focus to the page.
    WidgetsBinding.instance.addPostFrameCallback((_) => scheduleMicrotask(() => _move(neighbour, last.$2)));
  }

  void _move(String? row, int control) {
    if (!mounted) return;
    final node = _rows.entries.where((entry) => entry.value == row).firstOrNull?.key;
    final target = control < 0 ? null : node?.traversalDescendants.elementAtOrNull(control);
    if (target == null) return widget.onNone();
    target.requestFocus();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// One row of a [KeptFocus].
class KeptFocusRow extends StatefulWidget {
  const KeptFocusRow({super.key, required this.id, required this.child});

  final String id;
  final Widget child;

  @override
  State<KeptFocusRow> createState() => _KeptFocusRowState();
}

class _KeptFocusRowState extends State<KeptFocusRow> {
  final _node = FocusNode(debugLabel: 'row', canRequestFocus: false, skipTraversal: true);
  _KeptFocusState? _list;

  @override
  void initState() {
    super.initState();
    _list = context.findAncestorStateOfType<_KeptFocusState>();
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
