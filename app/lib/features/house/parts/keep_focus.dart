import 'dart:async';

import 'package:flutter/widgets.dart';

/// Whether the keyboard is still in [scope] (a row, a form), or nowhere because its control went away. An answer that
/// comes late moves the focus only then: never from a field that the person has gone on to use.
///
/// A stand-in, with the rest of this file, for the focus rescue that the app will share.
bool keyboardStillIn(FocusNode scope) {
  final focused = FocusManager.instance.primaryFocus;
  return keyboardIsNowhere || focused == scope || scope.descendants.contains(focused);
}

/// Whether no control has the keyboard. The page then holds it (`PageScroll`), or the part of it that the app itself
/// moved the focus to (a [FocusPlace]).
bool get keyboardIsNowhere {
  final focused = FocusManager.instance.primaryFocus;
  return focused == null || focused is FocusScopeNode || (focused.skipTraversal && focused.children.isNotEmpty);
}

/// Moves the keyboard to [target] once the page has been drawn again, if it is then still in [scope] or nowhere.
/// [target] can be a control that the next frame brings.
void moveKeyboard(FocusNode target, {required FocusNode scope}) {
  WidgetsBinding.instance
    ..addPostFrameCallback((_) {
      // The page takes the focus of a control that went away in a microtask of its own, and Flutter carries that out in
      // the next one.
      scheduleMicrotask(
        () => scheduleMicrotask(() {
          if (target.context != null && keyboardStillIn(scope)) target.requestFocus();
        }),
      );
    })
    ..ensureVisualUpdate();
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
