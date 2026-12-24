import 'package:flutter/widgets.dart';

import 'keep_focus.dart';

/// Holds a password that is typed in a [FreshPasswordField]. After [clear] the field is a new one.
///
/// To empty the text is not enough: the field's undo gives it back. The browser's copies go with the old field
/// (`BrowserField`).
class PasswordController extends TextEditingController {
  int _round = 0;

  @override
  void clear() {
    _round++;
    super.clear();
  }
}

/// Around a password field whose [controller] is emptied while the form stays, for example after a refused password.
///
/// ```dart
/// PasswordGroup(
///   child: FreshPasswordField(
///     controller: _password,
///     focusNode: _node,
///     builder: (node) => PasswordField(controller: _password, focusNode: node, …),
///   ),
/// )
/// ```
///
/// Put it inside the `PasswordGroup`, which must stay when the field is replaced: at the end of a group the browser
/// closes whatever field is being typed in.
class FreshPasswordField extends StatelessWidget {
  const FreshPasswordField({super.key, required this.controller, required this.focusNode, required this.builder});

  final PasswordController controller;
  final FocusNode focusNode;

  /// Builds the field. Give it the node that this hands over, which is not always there.
  final Widget Function(FocusNode? node) builder;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => _Fresh(key: ValueKey(controller._round), node: focusNode, builder: builder),
  );
}

/// A field that took the place of another one with the same [node]. When the node has the focus already, neither the new
/// field nor the browser is told, and nothing can be typed in it. So the field starts without the node, and the focus
/// comes back to it once it is on the page.
class _Fresh extends StatefulWidget {
  const _Fresh({super.key, required this.node, required this.builder});

  final FocusNode node;
  final Widget Function(FocusNode? node) builder;

  @override
  State<_Fresh> createState() => _FreshState();
}

class _FreshState extends State<_Fresh> {
  late bool _hasNode = !widget.node.hasFocus;

  @override
  void initState() {
    super.initState();
    if (_hasNode) return;
    // To nowhere. By itself it would go back to what had it before, the key that was pressed.
    widget.node.unfocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _hasNode = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // Not when the person went on to something else meanwhile.
        if (mounted && keyboardIsNowhere) widget.node.requestFocus();
      });
    });
  }

  @override
  Widget build(BuildContext context) => widget.builder(_hasNode ? widget.node : null);
}
