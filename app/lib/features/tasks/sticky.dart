import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The box that a [Sticky] never leaves.
class StickyArea extends SingleChildRenderObjectWidget {
  const StickyArea({super.key, required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderStickyArea();
}

class _RenderStickyArea extends RenderProxyBox {}

/// Stays [top] below the top of the window while the page scrolls its [StickyArea] by, as `position: sticky` does. It
/// needs a [StickyArea] and a scrolling page around it.
class Sticky extends SingleChildRenderObjectWidget {
  const Sticky({super.key, this.top = 0, required Widget super.child});

  final double top;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSticky(top, Scrollable.of(context).position);

  @override
  void updateRenderObject(BuildContext context, covariant RenderObject renderObject) => (renderObject as _RenderSticky)
    ..top = top
    ..position = Scrollable.of(context).position;
}

class _RenderSticky extends RenderProxyBox {
  _RenderSticky(this._top, this._position);

  double _top;
  set top(double value) {
    if (value == _top) return;
    _top = value;
    _moved();
  }

  ScrollPosition _position;
  set position(ScrollPosition value) {
    if (value == _position) return;
    if (attached) _position.removeListener(_moved);
    _position = value;
    if (attached) _position.addListener(_moved);
    _moved();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _position.addListener(_moved);
  }

  @override
  void detach() {
    _position.removeListener(_moved);
    super.detach();
  }

  void _moved() {
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  /// How far it stands below its place.
  Offset get _shift {
    RenderObject? area = parent;
    while (area != null && area is! _RenderStickyArea) {
      area = area.parent;
    }
    final viewport = RenderAbstractViewport.maybeOf(this);
    if (area is! _RenderStickyArea || viewport == null || !_position.hasPixels) return Offset.zero;
    final inArea = MatrixUtils.transformPoint(getTransformTo(area), Offset.zero).dy;
    final inPage = viewport.getOffsetToReveal(area, 0).offset + inArea;
    final room = math.max(0.0, area.size.height - inArea - size.height);
    return Offset(0, (_position.pixels + _top - inPage).clamp(0, room));
  }

  @override
  void paint(PaintingContext context, Offset offset) => super.paint(context, offset + _shift);

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    final shift = _shift;
    transform.translateByDouble(shift.dx, shift.dy, 0, 1);
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) => result.addWithPaintOffset(
    offset: _shift,
    position: position,
    hitTest: (result, position) => super.hitTest(result, position: position),
  );
}

/// A part of a page under a [head] that stays at the top of the window while the part is read. A control in [child]
/// that Tab brings under the head moves clear of it.
class StickyPart extends StatefulWidget {
  const StickyPart({super.key, required this.head, required this.child});

  final Widget head;
  final Widget child;

  @override
  State<StickyPart> createState() => _StickyPartState();
}

class _StickyPartState extends State<StickyPart> {
  final _head = GlobalKey();
  final _body = GlobalKey();

  /// The room of the focus ring.
  static const double _ring = 6;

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

  /// Only for the Tab key: a page that moves under a pointer takes the control away from it.
  void _onFocus() {
    if (!mounted || !HardwareKeyboard.instance.logicalKeysPressed.contains(LogicalKeyboardKey.tab)) return;
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused == null) return;
    var inside = false;
    focused.visitAncestorElements((element) => !(inside = element == _body.currentContext));
    if (!inside) return;
    final control = focused.findRenderObject();
    final head = _head.currentContext?.findRenderObject();
    if (control is! RenderBox || head is! RenderBox || !control.hasSize || !head.hasSize) return;
    final covered = head.localToGlobal(Offset(0, head.size.height)).dy + _ring - control.localToGlobal(Offset.zero).dy;
    if (covered <= 0) return;
    final position = Scrollable.of(context).position;
    position.jumpTo(math.max(position.minScrollExtent, position.pixels - covered));
  }

  @override
  Widget build(BuildContext context) => StickyArea(
    // The head comes last, so that it is drawn over the rows and takes the presses there. A reader gets it first.
    child: Column(
      verticalDirection: VerticalDirection.up,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          key: _body,
          container: true,
          explicitChildNodes: true,
          sortKey: const OrdinalSortKey(1),
          child: widget.child,
        ),
        Semantics(
          container: true,
          explicitChildNodes: true,
          sortKey: const OrdinalSortKey(0),
          child: Sticky(
            child: KeyedSubtree(key: _head, child: widget.head),
          ),
        ),
      ],
    ),
  );
}
