import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// A line drawn along a text: under it or through it. Flutter's own decorations have no offset and no width in pixels.
@immutable
class TextRule {
  const TextRule(this.color, {required this.fromBaseline, this.width = 2});

  final Color color;

  /// The top of the line, below the baseline (negative: above it), as a share of the font size.
  final double fromBaseline;
  final double width;
}

/// A text of the design. Use it in place of [Text].
///
/// It takes exactly the height that its style asks for, line by line. [Text] rounds the height up to a whole pixel, and
/// a column of texts then grows away from the design. A long word breaks in its box, never past it.
class ArcadeText extends StatelessWidget {
  const ArcadeText(
    String this.data, {
    super.key,
    required this.style,
    this.textAlign,
    this.maxLines,
    this.semanticsLabel,
    this.rule,
  }) : span = null;

  /// Several styles in one text. [style] gives the height of the lines.
  const ArcadeText.rich(
    InlineSpan this.span, {
    super.key,
    required this.style,
    this.textAlign,
    this.maxLines,
    this.semanticsLabel,
    this.rule,
  }) : data = null;

  final String? data;
  final InlineSpan? span;
  final TextStyle style;
  final TextAlign? textAlign;

  /// Cuts the text with an ellipsis after so many lines.
  final int? maxLines;
  final String? semanticsLabel;
  final TextRule? rule;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.textScalerOf(context).scale(style.fontSize!);
    return _LineBox(
      lineHeight: size * style.height!,
      pixel: 1 / MediaQuery.devicePixelRatioOf(context),
      rule: rule,
      fontSize: size,
      child: Text.rich(
        span ?? TextSpan(text: data),
        style: style,
        textAlign: textAlign,
        maxLines: maxLines,
        overflow: maxLines == null ? null : TextOverflow.ellipsis,
        semanticsLabel: semanticsLabel,
      ),
    );
  }
}

class _LineBox extends SingleChildRenderObjectWidget {
  const _LineBox({required this.lineHeight, required this.pixel, required this.fontSize, this.rule, super.child});

  final double lineHeight;
  final double pixel;
  final double fontSize;
  final TextRule? rule;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderLineBox(lineHeight, pixel, fontSize, rule);

  @override
  void updateRenderObject(BuildContext context, _RenderLineBox box) => box.update(lineHeight, pixel, fontSize, rule);
}

class _RenderLineBox extends RenderProxyBox {
  _RenderLineBox(this._lineHeight, this._pixel, this._fontSize, this._rule);

  double _lineHeight;
  double _pixel;
  double _fontSize;
  TextRule? _rule;

  void update(double lineHeight, double pixel, double fontSize, TextRule? rule) {
    if (lineHeight != _lineHeight || pixel != _pixel) markNeedsLayout();
    if (rule != _rule) markNeedsPaint();
    _lineHeight = lineHeight;
    _pixel = pixel;
    _fontSize = fontSize;
    _rule = rule;
  }

  int _lines(double height) => (height / _lineHeight + 0.001).floor();

  double _exact(double height) {
    final lines = _lines(height);
    return lines < 1 ? height : (lines * _lineHeight / _pixel).round() * _pixel;
  }

  @override
  void performLayout() {
    child!.layout(constraints, parentUsesSize: true);
    size = constraints.constrain(Size(child!.size.width, _exact(child!.size.height)));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final size = child!.getDryLayout(constraints);
    return constraints.constrain(Size(size.width, _exact(size.height)));
  }

  @override
  double computeMinIntrinsicHeight(double width) => _exact(super.computeMinIntrinsicHeight(width));

  @override
  double computeMaxIntrinsicHeight(double width) => _exact(super.computeMaxIntrinsicHeight(width));

  /// The text itself. Where a text can be selected, other boxes stand around it.
  static RenderParagraph? _paragraph(RenderObject box) {
    RenderParagraph? found;
    box.visitChildren((child) => found ??= child is RenderParagraph ? child : _paragraph(child));
    return found;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    final rule = _rule;
    if (rule == null) return;
    final text = _paragraph(this);
    if (text == null) return;
    final length = text.text.toPlainText().length;
    final boxes = text.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: length));
    final baseline = child!.getDistanceToBaseline(TextBaseline.alphabetic, onlyReal: true) ?? 0;
    final lines = <int, Rect>{};
    for (final box in boxes) {
      final rect = box.toRect();
      final line = (rect.center.dy / _lineHeight).floor();
      lines[line] = lines[line]?.expandToInclude(rect) ?? rect;
    }
    for (final MapEntry(key: line, value: rect) in lines.entries) {
      final y = ((baseline + line * _lineHeight + rule.fromBaseline * _fontSize) / _pixel).round() * _pixel;
      context.canvas.drawRect(
        Rect.fromLTWH(rect.left, y, rect.width, rule.width).shift(offset),
        Paint()..color = rule.color,
      );
    }
  }
}

/// The width that [text] takes on one line, at the person's text size.
double naturalWidth(BuildContext context, String text, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textScaler: MediaQuery.textScalerOf(context),
    textDirection: TextDirection.ltr,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width.ceilToDouble();
}
