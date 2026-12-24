import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import '../core/l10n/l10n.dart';

/// One part of the frame, at its place in the order of the Tab key and of a screen reader.
class ShellPart extends StatelessWidget {
  const ShellPart({super.key, required this.order, this.role, this.focusNode, required this.child});

  final double order;
  final SemanticsRole? role;

  /// For a part that the app itself moves the focus to.
  final FocusNode? focusNode;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final node = focusNode;
    return FocusTraversalOrder(
      order: NumericFocusOrder(order),
      child: FocusTraversalGroup(
        child: ListenableBuilder(
          listenable: node ?? const AlwaysStoppedAnimation(0),
          builder: (context, child) => Semantics(
            container: true,
            explicitChildNodes: true,
            sortKey: OrdinalSortKey(order),
            role: role,
            label: role == SemanticsRole.navigation ? context.l10n.shellNavLabel : null,
            focusable: node == null ? null : true,
            focused: node?.hasPrimaryFocus,
            child: child,
          ),
          child: node == null ? child : Focus(focusNode: node, includeSemantics: false, child: child),
        ),
      ),
    );
  }
}
