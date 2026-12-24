import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Keeps its child to [width] at most. [ConstrainedBox] does the same, but it answers a question about its height as if
/// the child had the whole width, so a row of equal height comes out too low for a text that wraps.
class MaxWidth extends SingleChildRenderObjectWidget {
  const MaxWidth(this.width, {super.key, required super.child});

  final double width;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderMaxWidth(width);

  @override
  void updateRenderObject(BuildContext context, covariant RenderObject renderObject) =>
      (renderObject as _RenderMaxWidth).widest = width;
}

class _RenderMaxWidth extends RenderConstrainedBox {
  _RenderMaxWidth(this._widest) : super(additionalConstraints: BoxConstraints(maxWidth: _widest));

  double _widest;
  set widest(double value) {
    _widest = value;
    additionalConstraints = BoxConstraints(maxWidth: value);
  }

  @override
  double computeMinIntrinsicHeight(double width) => super.computeMinIntrinsicHeight(math.min(width, _widest));

  @override
  double computeMaxIntrinsicHeight(double width) => super.computeMaxIntrinsicHeight(math.min(width, _widest));
}
