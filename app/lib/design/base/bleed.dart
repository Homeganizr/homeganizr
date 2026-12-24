import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Lets its child reach past its place by [by] on each side, as a negative margin does. The part outside can be
/// pressed too, as long as it is inside the box around it.
class Bleed extends SingleChildRenderObjectWidget {
  const Bleed({super.key, required this.by, required Widget super.child});

  final EdgeInsets by;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderBleed(by);

  @override
  void updateRenderObject(BuildContext context, covariant RenderObject renderObject) =>
      (renderObject as _RenderBleed).by = by;
}

class _RenderBleed extends RenderShiftedBox {
  _RenderBleed(this._by) : super(null);

  EdgeInsets _by;
  set by(EdgeInsets value) {
    if (value == _by) return;
    _by = value;
    markNeedsLayout();
  }

  BoxConstraints _wider(BoxConstraints c) => BoxConstraints(
    minWidth: c.minWidth + (c.minWidth > 0 ? _by.horizontal : 0),
    maxWidth: c.maxWidth + _by.horizontal,
    minHeight: c.minHeight + (c.minHeight > 0 ? _by.vertical : 0),
    maxHeight: c.maxHeight + _by.vertical,
  );

  @override
  void performLayout() {
    child!.layout(_wider(constraints), parentUsesSize: true);
    (child!.parentData! as BoxParentData).offset = Offset(-_by.left, -_by.top);
    size = constraints.constrain(_by.deflateSize(child!.size));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      constraints.constrain(_by.deflateSize(child!.getDryLayout(_wider(constraints))));

  @override
  double computeMinIntrinsicWidth(double height) => super.computeMinIntrinsicWidth(height) - _by.horizontal;
  @override
  double computeMaxIntrinsicWidth(double height) => super.computeMaxIntrinsicWidth(height) - _by.horizontal;
  @override
  double computeMinIntrinsicHeight(double width) =>
      super.computeMinIntrinsicHeight(width + _by.horizontal) - _by.vertical;
  @override
  double computeMaxIntrinsicHeight(double width) =>
      super.computeMaxIntrinsicHeight(width + _by.horizontal) - _by.vertical;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      _by.inflateRect(Offset.zero & size).contains(position) && hitTestChildren(result, position: position);
}
