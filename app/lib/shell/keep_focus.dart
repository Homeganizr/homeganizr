import 'dart:async';

import 'package:flutter/widgets.dart';

import 'route_change.dart';

/// Whether the keyboard is still in [scope] (a row, a form), or nowhere because its control went away. An answer that
/// comes late moves the focus only then: never from a field that the person has gone on to use.
bool keyboardStillIn(FocusNode scope) {
  final focused = FocusManager.instance.primaryFocus;
  return keyboardIsNowhere || focused == scope || scope.descendants.contains(focused);
}

/// Whether no control has the keyboard. The heading of the screen then holds it, where the app puts it when a control
/// goes away (`RouteChange`), or the page itself, or a [FocusPlace].
bool get keyboardIsNowhere {
  final focused = FocusManager.instance.primaryFocus;
  return focused == null ||
      focused is FocusScopeNode ||
      (focused.skipTraversal && focused.children.isNotEmpty) ||
      focused.context?.findAncestorWidgetOfExactType<ScreenHeading>() != null;
}

/// Moves the keyboard to [target] once the page has been drawn again, if it is then still in [scope] or nowhere.
/// [target] can be a control that the next frame brings.
///
/// In between, the app gives the focus to the heading of the screen and scrolls to it. The page goes back to where the
/// person was before [target] takes over.
void moveKeyboard(FocusNode target, {required FocusNode scope}) {
  WidgetsBinding.instance
    ..addPostFrameCallback((_) {
      final context = target.context;
      final page = context == null || !context.mounted ? null : Scrollable.maybeOf(context)?.position;
      final before = page?.pixels;
      // The page takes the focus of a control that went away in a microtask of its own, and Flutter carries that out in
      // the next one.
      scheduleMicrotask(
        () => scheduleMicrotask(() {
          if (!(target.context?.mounted ?? false) || !keyboardStillIn(scope)) return;
          if (page != null && before != null && page.pixels != before) {
            page.jumpTo(before.clamp(page.minScrollExtent, page.maxScrollExtent));
          }
          target.requestFocus();
        }),
      );
    })
    ..ensureVisualUpdate();
}

/// The [rows] after [id], then those before it, the nearest first: where the keyboard goes when the row [id] leaves its
/// list. [rows] is the list as it was, so take the first one that is still there. Empty when [id] was not in it.
List<T> neighboursOf<T>(List<T> rows, T id) {
  final at = rows.indexOf(id);
  return at < 0 ? const [] : [...rows.skip(at + 1), ...rows.take(at).toList().reversed];
}

/// A part of the page (a panel, a list, a form) that can hold the keyboard when the control in it went away, and that is
/// the `scope` of [keyboardStillIn]. It is no stop for the Tab key: the next Tab goes to its first control. It has no
/// ring, because nothing in it can be pressed.
class FocusPlace extends StatelessWidget {
  const FocusPlace({super.key, required this.node, required this.child});

  /// Make it with [placeNode].
  final FocusNode node;
  final Widget child;

  static FocusNode placeNode(String name) => FocusNode(debugLabel: name, skipTraversal: true);

  @override
  Widget build(BuildContext context) => Focus(focusNode: node, includeSemantics: false, child: child);
}
