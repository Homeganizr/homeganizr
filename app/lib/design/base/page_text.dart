import 'package:flutter/widgets.dart';

/// The focus of the page's text, for Copy. It is no stop for the Tab key.
///
/// The selection of the page takes the focus 100 ms after a mouse button went down anywhere in it, also in a field,
/// which then lost its caret until the release. While a press that began in a field is held ([hold]), it does not.
class PageTextFocus extends FocusNode {
  PageTextFocus() : super(debugLabel: 'text of the page', skipTraversal: true);

  static int? _held;

  static void hold(PointerDownEvent event) => _held = event.pointer;

  static void release(PointerEvent event) {
    if (_held == event.pointer) _held = null;
  }

  @override
  void requestFocus([FocusNode? node]) {
    if (node == null && _held != null) return;
    super.requestFocus(node);
  }
}

/// The focus of the page around a control. When the control that has the focus goes away or is disabled, the page takes
/// it, as in a browser. Flutter would give it back to what had it before: a field somewhere else, to which the page then
/// jumps and which opens the keyboard.
class PageFocus extends InheritedWidget {
  const PageFocus({super.key, required this.node, required super.child});

  final FocusNode node;

  static FocusNode? of(BuildContext context) => context.getInheritedWidgetOfExactType<PageFocus>()?.node;

  @override
  bool updateShouldNotify(PageFocus old) => node != old.node;
}
