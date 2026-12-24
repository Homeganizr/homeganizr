import 'dart:async';

import 'package:flutter/widgets.dart';

import 'task_actions.dart';

/// The controls of a row.
enum RowPart { check, title, discard, undo }

/// A row as it is drawn: its name on the screen, and what is being done to it in its undo time.
typedef DrawnRow = ({String name, TaskAction? waiting});

/// A section or a date as it is drawn, with the rows that the filter leaves.
typedef DrawnGroup = ({String id, List<DrawnRow> rows});

/// Keeps the focus on a screen of rows. The state of the screen owns one:
///
/// ```dart
/// final _focus = TaskRowFocus();
/// _focus.drawn(groups); // in each build
/// checkFocusNode: _focus.of(name, RowPart.check), // and the other parts of the row
/// ```
///
/// - The check keeps the focus when it is pressed. After Discard the focus goes to the Undo key, and after Undo back to
///   the control that was pressed.
/// - When a control that had the focus goes, the focus goes to the same control where the row stands now, else to the
///   next row, the one before it, the heading of the group.
/// - A focus that is somewhere else stays there.
///
/// It adds to `RouteChange`, which gives the focus of any control that goes to the heading of the page. That is also the
/// last place here: when no row and no heading of a group is left, this class does nothing. What `RouteChange` cannot
/// know is which row stood beside the one that left.
///
/// The name of a row is the screen's own, used once on the screen: the occurrence on Now, `<date>/<name>` on Upcoming.
class TaskRowFocus {
  TaskRowFocus() {
    FocusManager.instance.addListener(_moved);
  }

  final _nodes = <_Spot, FocusNode>{};
  List<DrawnGroup> _groups = const [];
  List<DrawnGroup> _next = const [];
  bool _checking = false;
  bool _disposed = false;

  /// Where the focus was when the screen was last drawn, or null when it was on nothing of ours.
  _Place? _place;

  /// The node of a control of the row [name].
  FocusNode of(String name, RowPart part) => _node((row: name, what: part), skipTraversal: false);

  /// The node for the `FocusTarget` around the heading of the group [id].
  FocusNode heading(String id) => _node((row: null, what: 'heading.$id'), skipTraversal: true);

  FocusNode _node(_Spot spot, {required bool skipTraversal}) =>
      _nodes[spot] ??= FocusNode(debugLabel: '$spot', skipTraversal: skipTraversal);

  /// Tells what this build of the screen draws.
  void drawn(List<DrawnGroup> groups) {
    _next = groups;
    if (_checking) return;
    _checking = true;
    // After the frame, and after `RouteChange` has given the focus of a control that went to the heading of the page.
    WidgetsBinding.instance.addPostFrameCallback((_) => scheduleMicrotask(_check));
  }

  void dispose() {
    _disposed = true;
    FocusManager.instance.removeListener(_moved);
    for (final node in _nodes.values) {
      node.dispose();
    }
  }

  void _moved() {
    final focused = FocusManager.instance.primaryFocus;
    final spot = _nodes.entries.where((entry) => entry.value == focused).firstOrNull?.key;
    if (spot != null) {
      _place = _placeOf(spot);
    } else if (_place case final place? when _canFocus(place.spot)) {
      // The member went elsewhere. When the control has gone instead, `_check` looks for the next one.
      _place = null;
    }
  }

  void _check() {
    if (_disposed) return;
    _checking = false;
    _groups = _next;
    final place = _place;
    if (place != null) {
      final now = _placeOf(place.spot);
      // It stands elsewhere in the tree, in another section. The page has taken its focus meanwhile.
      final moved = now.at != place.at;
      if (_canFocus(place.spot) && !moved) {
        _place = now;
      } else {
        _rescue(place);
      }
    }
    final names = {
      for (final group in _groups)
        for (final row in group.rows) row.name,
    };
    _nodes.removeWhere((spot, node) {
      final gone = spot.row != null && !names.contains(spot.row);
      if (gone) node.dispose();
      return gone;
    });
  }

  void _rescue(_Place place) {
    final (:row, :what) = place.spot;
    final spot = row == null ? null : _inRow(row, what, place.waiting) ?? _beside(place) ?? _headingOf(place.group);
    if (spot == null) {
      // The heading of the page has it.
      _place = null;
      return;
    }
    final node = _nodes[spot]!..requestFocus();
    // The smallest move that shows it, with room for its focus ring. The page ends above the bar of a phone.
    if (node.context?.findRenderObject() case final RenderBox box when box.hasSize) {
      box.showOnScreen(rect: (Offset.zero & box.size).inflate(6));
    }
  }

  /// The same control of the row, or the one that took its place.
  _Spot? _inRow(String name, Object part, TaskAction? before) {
    final row = _find(name);
    if (row == null) return null;
    if (row.waiting != null) return _first(name, [part, RowPart.undo]);
    return _first(name, [
      part,
      if (part == RowPart.undo && before == TaskAction.discard) RowPart.discard,
      RowPart.check,
      RowPart.title,
    ]);
  }

  _Spot? _beside(_Place place) {
    for (final name in place.neighbours) {
      final row = _find(name);
      if (row == null || row.waiting != null) continue;
      if (_first(name, const [RowPart.check, RowPart.title]) case final spot?) return spot;
    }
    return null;
  }

  _Spot? _headingOf(String? group) {
    final spot = (row: null, what: 'heading.$group' as Object);
    return _canFocus(spot) ? spot : null;
  }

  _Spot? _first(String name, List<Object> parts) =>
      parts.map((part) => (row: name, what: part)).where(_canFocus).firstOrNull;

  bool _canFocus(_Spot spot) {
    final node = _nodes[spot];
    return node != null && node.canRequestFocus && (node.context?.mounted ?? false);
  }

  DrawnRow? _find(String name) => _groups.expand((group) => group.rows).where((row) => row.name == name).firstOrNull;

  _Place _placeOf(_Spot spot) {
    final at = _nodes[spot]?.context;
    for (final group in _groups) {
      final index = group.rows.indexWhere((row) => row.name == spot.row);
      if (index < 0) continue;
      return (
        spot: spot,
        at: at,
        group: group.id,
        waiting: group.rows[index].waiting,
        neighbours: [
          for (final row in [...group.rows.skip(index + 1), ...group.rows.take(index).toList().reversed])
            if (row.waiting == null) row.name,
        ],
      );
    }
    return (spot: spot, at: at, group: null, waiting: null, neighbours: const []);
  }
}

/// A control: [what] is a [RowPart] of [row], or the heading of a group.
typedef _Spot = ({String? row, Object what});

/// [at]: where its widget stood in the tree. [neighbours]: the open rows after it, then those before it, the nearest
/// first.
typedef _Place = ({_Spot spot, BuildContext? at, String? group, TaskAction? waiting, List<String> neighbours});
