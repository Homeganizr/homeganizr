import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'linked_text.dart';

/// A line drawn along a text: under it or through it. Flutter's own decorations have no offset and no width in pixels.
@immutable
class TextRule {
  const TextRule(this.color, {required this.fromBaseline, this.width = 2, this.range});

  final Color color;

  /// The top of the line, below the baseline (negative: above it), as a share of the font size.
  final double fromBaseline;
  final double width;

  /// The letters that it goes along. Null: the whole text.
  final TextRange? range;
}

/// A text of the design. Use it in place of [Text].
///
/// It takes the height that its style asks for, line by line, and its letters stand where a browser puts them. [Text]
/// rounds each line to a whole pixel, and a column of texts then grows away from the design. A long word breaks in its
/// box, never past it.
class ArcadeText extends StatelessWidget {
  const ArcadeText(
    String this.data, {
    super.key,
    required this.style,
    this.textAlign,
    this.maxLines,
    this.semanticsLabel,
    this.rule,
    this.centred = false,
  }) : span = null;

  /// Several styles in one text, and a link (`TextLink.span`). [style] gives the height of the lines.
  const ArcadeText.rich(
    InlineSpan this.span, {
    super.key,
    required this.style,
    this.textAlign,
    this.maxLines,
    this.semanticsLabel,
    this.rule,
    this.centred = false,
  }) : data = null;

  final String? data;
  final InlineSpan? span;
  final TextStyle style;
  final TextAlign? textAlign;

  /// Cuts the text with an ellipsis after so many lines.
  final int? maxLines;
  final String? semanticsLabel;
  final TextRule? rule;

  /// Leaves the same room above and below the letters: for the label of a key, which stands in the middle of it.
  /// Otherwise an odd pixel goes below them, as in a browser.
  final bool centred;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final size = scaler.scale(style.fontSize!);
    final font = FontHeight.of(style, scaler);
    final lead = (size * style.height! - font.total) / 2;
    final link = switch (span) {
      final span? => LinkSpan.find(span),
      null => null,
    };
    final text = _LineBox(
      lineHeight: size * style.height!,
      baseline: (centred ? lead : lead.floorToDouble()) + font.ascent,
      pixel: 1 / MediaQuery.devicePixelRatioOf(context),
      rule: switch (link) {
        (final link, final range) => TextRule(
          link.style!.color!,
          fromBaseline: 3 / style.fontSize!,
          width: 1,
          range: range,
        ),
        null => rule,
      },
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
    if (link == null) return text;
    return LinkedText(sentence: span!.toPlainText(), link: link.$1, range: link.$2, child: text);
  }
}

/// How far the letters of a font reach above and below their baseline, in the whole pixels that a browser counts with.
@immutable
class FontHeight {
  const FontHeight._(this.ascent, this.descent);

  factory FontHeight.of(TextStyle style, TextScaler scaler) {
    final size = scaler.scale(style.fontSize!);
    return _known.putIfAbsent((style.fontFamily, style.fontWeight, size), () {
      final painter = TextPainter(
        text: TextSpan(
          text: 'x',
          style: style.copyWith(fontSize: size, height: kTextHeightNone),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final line = painter.computeLineMetrics().first;
      painter.dispose();
      return FontHeight._(line.ascent.roundToDouble(), line.descent.roundToDouble());
    });
  }

  static final _known = <(String?, FontWeight?, double), FontHeight>{};

  final double ascent;
  final double descent;

  /// The height of a browser's caret in this font.
  double get total => ascent + descent;
}

class _LineBox extends SingleChildRenderObjectWidget {
  const _LineBox({
    required this.lineHeight,
    required this.baseline,
    required this.pixel,
    required this.fontSize,
    this.rule,
    super.child,
  });

  final double lineHeight;

  /// Where the letters of the first line stand.
  final double baseline;
  final double pixel;
  final double fontSize;
  final TextRule? rule;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderLineBox(lineHeight, baseline, pixel, fontSize, rule);

  @override
  void updateRenderObject(BuildContext context, _RenderLineBox box) =>
      box.update(lineHeight, baseline, pixel, fontSize, rule);
}

class _RenderLineBox extends RenderShiftedBox {
  _RenderLineBox(this._lineHeight, this._baseline, this._pixel, this._fontSize, this._rule) : super(null);

  double _lineHeight;
  double _baseline;
  double _pixel;
  double _fontSize;
  TextRule? _rule;

  void update(double lineHeight, double baseline, double pixel, double fontSize, TextRule? rule) {
    if (lineHeight != _lineHeight || baseline != _baseline || pixel != _pixel) markNeedsLayout();
    if (rule != _rule) markNeedsPaint();
    _lineHeight = lineHeight;
    _baseline = baseline;
    _pixel = pixel;
    _fontSize = fontSize;
    _rule = rule;
  }

  /// From one line to the next: Flutter draws them a whole number of pixels apart.
  double get _pitch => math.max(1, _lineHeight.roundToDouble());

  /// The height in the design of a text that Flutter draws [height] tall. The two differ by less than half a pixel for
  /// each line; the box of a long text gives way before its last line would stand out of it.
  double _exact(double height) {
    final lines = (height / _pitch).round();
    if (lines < 1) return height;
    return math.max((lines * _lineHeight / _pixel).round() * _pixel, height - 1);
  }

  double _shift(double? drawn) => drawn == null ? 0 : _baseline - drawn;

  @override
  void performLayout() {
    final text = child!..layout(constraints, parentUsesSize: true);
    size = constraints.constrain(Size(text.size.width, _exact(text.size.height)));
    (text.parentData! as BoxParentData).offset = Offset(
      0,
      _shift(text.getDistanceToBaseline(TextBaseline.alphabetic, onlyReal: true)),
    );
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final size = child!.getDryLayout(constraints);
    return constraints.constrain(Size(size.width, _exact(size.height)));
  }

  @override
  double? computeDryBaseline(BoxConstraints constraints, TextBaseline baseline) => _baseline;

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) => _baseline;

  @override
  double computeMinIntrinsicHeight(double width) => _exact(super.computeMinIntrinsicHeight(width));

  @override
  double computeMaxIntrinsicHeight(double width) => _exact(super.computeMaxIntrinsicHeight(width));

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    final rule = _rule;
    if (rule == null) return;
    final text = paragraphIn(this);
    if (text == null) return;
    final range = rule.range ?? TextRange(start: 0, end: text.text.toPlainText().length);
    final boxes = text.getBoxesForSelection(TextSelection(baseOffset: range.start, extentOffset: range.end));
    final shift = (child!.parentData! as BoxParentData).offset;
    final lines = <int, Rect>{};
    for (final box in boxes) {
      final rect = box.toRect();
      final line = (rect.center.dy / _pitch).floor();
      lines[line] = lines[line]?.expandToInclude(rect) ?? rect;
    }
    for (final MapEntry(key: line, value: rect) in lines.entries) {
      final y = ((_baseline + line * _pitch + rule.fromBaseline * _fontSize) / _pixel).round() * _pixel;
      context.canvas.drawRect(
        Rect.fromLTWH(rect.left, y, rect.width, rule.width).shift(offset + Offset(shift.dx, 0)),
        Paint()..color = rule.color,
      );
    }
  }
}

/// The text itself below [box]. Where a text can be selected, other boxes stand around it.
RenderParagraph? paragraphIn(RenderObject box) {
  RenderParagraph? found;
  box.visitChildren((child) => found ??= child is RenderParagraph ? child : paragraphIn(child));
  return found;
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
