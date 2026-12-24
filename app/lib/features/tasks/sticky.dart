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
///
/// Put it right under the row or the column that fills the area. Another box around it would get no press once this one
/// has moved out of it.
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

/// What stands under a head that stays at the top. A part of it that is brought into view comes clear of the head.
class _UnderHead extends SingleChildRenderObjectWidget {
  const _UnderHead({required this.head, required Widget super.child});

  final GlobalKey head;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderUnderHead(head);
}

class _RenderUnderHead extends RenderProxyBox {
  _RenderUnderHead(this._head);

  final GlobalKey _head;

  @override
  void showOnScreen({
    RenderObject? descendant,
    Rect? rect,
    Duration duration = Duration.zero,
    Curve curve = Curves.ease,
  }) {
    final head = _head.currentContext?.findRenderObject();
    if (descendant == null || head is! RenderBox || !head.hasSize) {
      return super.showOnScreen(descendant: descendant, rect: rect, duration: duration, curve: curve);
    }
    final shown = MatrixUtils.transformRect(descendant.getTransformTo(this), rect ?? descendant.paintBounds);
    super.showOnScreen(
      descendant: this,
      rect: Rect.fromLTRB(shown.left, shown.top - head.size.height, shown.right, shown.bottom),
      duration: duration,
      curve: curve,
    );
  }
}

/// A part of a page under a [head] that stays at the top of the window while the part is read. A control in [child]
/// that Tab or `showOnScreen` brings into view comes clear of the head.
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

  /// Only for the Tab key, which scrolls without `showOnScreen`. A page that moves under a pointer takes the control
  /// away from it.
  void _onFocus() {
    if (!mounted || !HardwareKeyboard.instance.logicalKeysPressed.contains(LogicalKeyboardKey.tab)) return;
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused == null) return;
    var inside = false;
    focused.visitAncestorElements((element) => !(inside = element == _body.currentContext));
    final control = focused.findRenderObject();
    if (!inside || control is! RenderBox || !control.hasSize) return;
    // With the room of the focus ring.
    control.showOnScreen(rect: (Offset.zero & control.size).inflate(6));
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
          child: _UnderHead(head: _head, child: widget.child),
        ),
        Sticky(
          child: Semantics(
            container: true,
            explicitChildNodes: true,
            sortKey: const OrdinalSortKey(0),
            child: KeyedSubtree(key: _head, child: widget.head),
          ),
        ),
      ],
    ),
  );
}
