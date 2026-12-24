import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// How a child of a [FlexWrap] takes part. A child without one is as wide as its content.
class FlexItem extends ParentDataWidget<FlexItemData> {
  const FlexItem({
    super.key,
    this.basis,
    this.grow = false,
    this.keepContent = false,
    this.maxWidth = double.infinity,
    this.pushToEnd = false,
    this.atTop = false,
    required super.child,
  });

  /// The width it starts from (CSS `flex-basis`). Its content's width when null.
  final double? basis;

  /// It takes a share of the room that is left on its line (`flex-grow: 1`).
  final bool grow;

  /// It never starts narrower than its content (`min-width: max-content`).
  final bool keepContent;
  final double maxWidth;

  /// The room that is left goes before it (`margin-left: auto`).
  final bool pushToEnd;

  /// It stands at the top of its line, whatever the others do (`align-self: flex-start`).
  final bool atTop;

  @override
  void applyParentData(RenderObject renderObject) {
    final data = renderObject.parentData! as FlexItemData;
    if (data.basis == basis &&
        data.grow == grow &&
        data.keepContent == keepContent &&
        data.maxWidth == maxWidth &&
        data.pushToEnd == pushToEnd &&
        data.atTop == atTop) {
      return;
    }
    data
      ..basis = basis
      ..grow = grow
      ..keepContent = keepContent
      ..maxWidth = maxWidth
      ..pushToEnd = pushToEnd
      ..atTop = atTop;
    renderObject.parent?.markNeedsLayout();
  }

  @override
  Type get debugTypicalAncestorWidgetClass => FlexWrap;
}

class FlexItemData extends ContainerBoxParentData<RenderBox> {
  double? basis;
  bool grow = false;
  bool keepContent = false;
  double maxWidth = double.infinity;
  bool pushToEnd = false;
  bool atTop = false;
}

/// A row that goes on to the next line when it is full, as `display: flex; flex-wrap: wrap` does. [Wrap] has no
/// `flex-grow` and no `margin-left: auto`, and the rows of the design need both.
class FlexWrap extends MultiChildRenderObjectWidget {
  const FlexWrap({
    super.key,
    this.columnGap = 0,
    this.rowGap = 0,
    this.align = CrossAxisAlignment.center,
    required super.children,
  });

  final double columnGap;
  final double rowGap;

  /// Across a line: start, center, end or stretch.
  final CrossAxisAlignment align;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderFlexWrap(columnGap, rowGap, align);

  @override
  void updateRenderObject(BuildContext context, covariant RenderObject renderObject) =>
      (renderObject as _RenderFlexWrap).update(columnGap, rowGap, align);
}

class _Placed {
  _Placed(this.child, this.data, this.width);

  final RenderBox child;
  final FlexItemData data;
  double width;
  Size size = Size.zero;
  Offset offset = Offset.zero;
}

class _RenderFlexWrap extends RenderBox
    with ContainerRenderObjectMixin<RenderBox, FlexItemData>, RenderBoxContainerDefaultsMixin<RenderBox, FlexItemData> {
  _RenderFlexWrap(this._columnGap, this._rowGap, this._align);

  double _columnGap;
  double _rowGap;
  CrossAxisAlignment _align;

  void update(double columnGap, double rowGap, CrossAxisAlignment align) {
    if (columnGap == _columnGap && rowGap == _rowGap && align == _align) return;
    _columnGap = columnGap;
    _rowGap = rowGap;
    _align = align;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! FlexItemData) child.parentData = FlexItemData();
  }

  double _start(RenderBox child, FlexItemData data, double available) {
    final content = data.basis == null || data.keepContent
        ? child.getMaxIntrinsicWidth(double.infinity).ceilToDouble()
        : 0.0;
    final wanted = math.min(data.basis ?? content, data.maxWidth);
    return math.min(data.keepContent ? math.max(wanted, content) : wanted, available);
  }

  (List<_Placed>, Size) _arrange(BoxConstraints constraints, Size Function(RenderBox, BoxConstraints) layout) {
    final available = constraints.maxWidth;
    final all = <_Placed>[];
    final lines = <List<_Placed>>[];
    var used = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final data = child.parentData! as FlexItemData;
      final item = _Placed(child, data, _start(child, data, available));
      all.add(item);
      final gap = lines.isEmpty || lines.last.isEmpty ? 0.0 : _columnGap;
      if (lines.isEmpty || used + gap + item.width > available + 0.01) {
        lines.add([item]);
        used = item.width;
      } else {
        lines.last.add(item);
        used += gap + item.width;
      }
    }

    var y = 0.0;
    var widest = 0.0;
    for (final line in lines) {
      if (y > 0) y += _rowGap;
      var free = available - line.fold(0.0, (sum, item) => sum + item.width) - _columnGap * (line.length - 1);
      final growing = line.where((item) => item.data.grow).toList();
      while (free.isFinite && free >= 1 && growing.isNotEmpty) {
        final share = free / growing.length;
        final full = growing.where((item) => item.width + share >= item.data.maxWidth).toList();
        if (full.isEmpty) {
          for (final item in growing) {
            item.width = (item.width + share).floorToDouble();
          }
          free = 0;
          break;
        }
        for (final item in full) {
          free -= item.data.maxWidth - item.width;
          item.width = item.data.maxWidth;
          growing.remove(item);
        }
      }

      var height = 0.0;
      for (final item in line) {
        final sized = item.data.grow || item.data.basis != null;
        item.size = layout(
          item.child,
          sized ? BoxConstraints.tightFor(width: item.width) : BoxConstraints(maxWidth: item.width),
        );
        height = math.max(height, item.size.height);
      }
      var x = 0.0;
      for (final item in line) {
        if (_align == CrossAxisAlignment.stretch && item.size.height < height) {
          item.size = layout(item.child, BoxConstraints.tightFor(width: item.size.width, height: height));
        }
        if (item.data.pushToEnd && free.isFinite && free > 0) {
          x += free;
          free = 0;
        }
        final spare = height - item.size.height;
        final dy = switch (_align) {
          _ when item.data.atTop => 0.0,
          CrossAxisAlignment.center => (spare / 2).floorToDouble(),
          CrossAxisAlignment.end => spare,
          _ => 0.0,
        };
        item.offset = Offset(x, y + dy);
        x += item.size.width + _columnGap;
      }
      widest = math.max(widest, x - _columnGap);
      y += height;
    }
    return (all, constraints.constrain(Size(available.isFinite ? available : widest, y)));
  }

  @override
  void performLayout() {
    final (placed, whole) = _arrange(constraints, (child, limits) {
      child.layout(limits, parentUsesSize: true);
      return child.size;
    });
    for (final item in placed) {
      item.data.offset = item.offset;
    }
    size = whole;
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _arrange(constraints, (child, limits) => child.getDryLayout(limits)).$2;

  @override
  double computeMinIntrinsicWidth(double height) {
    var widest = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      widest = math.max(widest, child.getMinIntrinsicWidth(double.infinity));
    }
    return widest;
  }

  @override
  double computeMaxIntrinsicWidth(double height) {
    var sum = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      if (sum > 0) sum += _columnGap;
      sum += _start(child, child.parentData! as FlexItemData, double.infinity);
    }
    return sum;
  }

  @override
  double computeMinIntrinsicHeight(double width) => computeDryLayout(BoxConstraints(maxWidth: width)).height;

  @override
  double computeMaxIntrinsicHeight(double width) => computeMinIntrinsicHeight(width);

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      defaultComputeDistanceToFirstActualBaseline(baseline);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);
}
