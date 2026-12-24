import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../base/page_text.dart';
import 'page_grid.dart';

/// The scrolling page of a screen, on the page's grid. Every screen puts its content in one.
///
/// The keys of a browser scroll it (Page Up, Page Down, Space, Home, End, the arrows) from the start, and after a click
/// on a part of the page that is no control: the page itself holds the focus until a control takes it. It is no stop for
/// the Tab key, and it leaves the focus to a control with `autofocus`.
///
/// On a phone, a tap beside a field closes the keyboard, as in a browser. Put the page in a [Scaffold]: it ends the page
/// above the keyboard, and the field then scrolls into view.
class PageScroll extends StatefulWidget {
  const PageScroll({super.key, this.controller, required this.child});

  final ScrollController? controller;
  final Widget child;

  @override
  State<PageScroll> createState() => _PageScrollState();
}

class _PageScrollState extends State<PageScroll> {
  ScrollController? _own;
  ScrollController get _controller => widget.controller ?? (_own ??= ScrollController());
  final _page = FocusNode(debugLabel: 'page', skipTraversal: true);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => scheduleMicrotask(_takeFocus));
  }

  /// After the controls with `autofocus`, which take theirs right after the frame.
  void _takeFocus() {
    if (mounted && FocusScope.of(context).focusedChild == null) _page.requestFocus();
  }

  @override
  void dispose() {
    _page.dispose();
    _own?.dispose();
    super.dispose();
  }

  static bool get _isTyping =>
      FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>() != null;

  /// The two keys that Flutter leaves alone. In a field they move the caret.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || !_controller.hasClients) return KeyEventResult.ignored;
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isShiftPressed || keyboard.isControlPressed || keyboard.isAltPressed || keyboard.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final position = _controller.position;
    final to = switch (event.logicalKey) {
      LogicalKeyboardKey.home => position.minScrollExtent,
      LogicalKeyboardKey.end => position.maxScrollExtent,
      _ => null,
    };
    if (to == null || _isTyping) return KeyEventResult.ignored;
    position.moveTo(to, duration: const Duration(milliseconds: 100), curve: Curves.easeInOut);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => PrimaryScrollController(
    controller: _controller,
    child: Focus(
      focusNode: _page,
      includeSemantics: false,
      onKeyEvent: _onKey,
      child: PageGrid(
        child: RawGestureDetector(
          behavior: HitTestBehavior.translucent,
          excludeFromSemantics: true,
          gestures: {
            _TapBesideField: GestureRecognizerFactoryWithHandlers<_TapBesideField>(
              _TapBesideField.new,
              (recognizer) => recognizer.onTap = _page.requestFocus,
            ),
          },
          child: PageFocus(
            node: _page,
            // The grid fills the window under a short page too.
            child: SizedBox.expand(child: SingleChildScrollView(primary: true, child: widget.child)),
          ),
        ),
      ),
    ),
  );
}

/// A tap of a finger while a field has the focus, on a part of the page that no control wants. Otherwise it leaves the
/// tap to the selection of the page's text.
class _TapBesideField extends TapGestureRecognizer {
  _TapBesideField() : super(supportedDevices: const {PointerDeviceKind.touch});

  @override
  bool isPointerAllowed(PointerDownEvent event) => _PageScrollState._isTyping && super.isPointerAllowed(event);
}
