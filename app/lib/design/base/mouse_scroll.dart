import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Lets a mouse scroll a sideways row, which Flutter leaves to a finger and a trackpad.
///
/// * The wheel moves the row while it can still move that way. At an end, and when everything fits, the page scrolls.
/// * The row can be dragged. The key under the pointer is then not pressed: see [draggedIn].
///
/// The drag is followed by hand. A key wins the gesture arena as soon as a mouse button goes down on it, so the scroll
/// view would never get a drag that starts on a key.
class MouseScroll extends StatefulWidget {
  const MouseScroll({super.key, required this.controller, required this.child});

  final ScrollController controller;

  /// The scroll view of [controller], horizontal.
  final Widget child;

  /// Whether the pointer that is going up in [context] has dragged the row, so that it presses nothing.
  static bool draggedIn(BuildContext context) =>
      context.findAncestorStateOfType<_MouseScrollState>()?._dragged ?? false;

  @override
  State<MouseScroll> createState() => _MouseScrollState();
}

class _MouseScrollState extends State<MouseScroll> {
  /// A click that shakes by less is still a click.
  static const _shake = 6.0;

  int? _pointer;
  double _from = 0;
  double _at = 0;
  bool _dragged = false;

  ScrollPosition? get _position => widget.controller.hasClients ? widget.controller.position : null;

  void _down(PointerDownEvent event) {
    _dragged = false;
    final mouse = event.kind == PointerDeviceKind.mouse && event.buttons == kPrimaryButton;
    _pointer = mouse ? event.pointer : null;
    _from = _at = event.position.dx;
  }

  void _move(PointerMoveEvent event) {
    final position = _position;
    if (event.pointer != _pointer || position == null || position.maxScrollExtent <= position.minScrollExtent) return;
    final x = event.position.dx;
    if (!_dragged && (x - _from).abs() < _shake) return;
    _dragged = true;
    position.jumpTo(_clamped(position, position.pixels + _at - x));
    _at = x;
  }

  /// The wheel of a mouse turns up and down. A sideways turn is the scroll view's own.
  void _signal(PointerSignalEvent event) {
    final position = _position;
    if (event is! PointerScrollEvent || position == null) return;
    final Offset(:dx, :dy) = event.scrollDelta;
    if (dx != 0 || dy == 0 || _clamped(position, position.pixels + dy) == position.pixels) return;
    // The first to ask gets the turn, and this stands inside the page.
    GestureBinding.instance.pointerSignalResolver.register(event, (_) => position.pointerScroll(dy));
  }

  double _clamped(ScrollPosition position, double pixels) =>
      pixels.clamp(position.minScrollExtent, position.maxScrollExtent);

  @override
  Widget build(BuildContext context) =>
      Listener(onPointerDown: _down, onPointerMove: _move, onPointerSignal: _signal, child: widget.child);
}
