import 'package:flutter/widgets.dart';

import '../widgets/task_card.dart' show LinkRing;
import 'input_modality.dart';

/// A text that the app itself moves the focus to: the heading of a screen that has just opened. It is no stop for the
/// Tab key. A screen reader reads it, the next Tab goes on from it, and the ring shows after a key press, as in a
/// browser.
class FocusTarget extends StatefulWidget {
  const FocusTarget({super.key, required this.node, required this.child});

  /// Make it with `skipTraversal: true`.
  final FocusNode node;
  final Widget child;

  @override
  State<FocusTarget> createState() => _FocusTargetState();
}

class _FocusTargetState extends State<FocusTarget> {
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    InputModality.instance.attach();
  }

  @override
  void dispose() {
    InputModality.instance.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: widget.node,
    // Below, on the text's own node: here they would go to whatever is around it.
    includeSemantics: false,
    onFocusChange: (focused) => setState(() => _focused = focused),
    child: MergeSemantics(
      child: Semantics(
        focusable: true,
        focused: _focused,
        child: ValueListenableBuilder(
          valueListenable: InputModality.instance.keyboard,
          builder: (context, keyboard, child) => LinkRing(focused: _focused && keyboard, child: child!),
          child: widget.child,
        ),
      ),
    ),
  );
}
