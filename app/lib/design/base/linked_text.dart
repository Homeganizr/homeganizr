import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../widgets/task_card.dart' show LinkRing;
import 'arcade_text.dart';
import 'pressable.dart';

/// The part of a sentence that is a link. `TextLink.span` makes it, and `ArcadeText.rich` draws it. A sentence has one
/// at most.
class LinkSpan extends TextSpan {
  const LinkSpan({
    required String super.text,
    required super.style,
    required this.id,
    required this.url,
    required this.onPressed,
  });

  final String id;
  final String url;
  final VoidCallback onPressed;

  /// The link in [sentence], and the letters that it takes there.
  static (LinkSpan, TextRange)? find(InlineSpan sentence) {
    (LinkSpan, TextRange)? found;
    var at = 0;
    sentence.visitChildren((span) {
      if (span is LinkSpan) found = (span, TextRange(start: at, end: at + span.text!.length));
      at += span is TextSpan ? span.text?.length ?? 0 : 1;
      return found == null;
    });
    return found;
  }
}

/// A sentence with a link that goes on to the next line with its words, as in a browser. The sentence is drawn as one
/// text; the link that can be pressed and focused lies over its letters.
class LinkedText extends StatelessWidget {
  const LinkedText({super.key, required this.sentence, required this.link, required this.range, required this.child});

  /// All the words.
  final String sentence;
  final LinkSpan link;
  final TextRange range;

  /// The drawn text.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // A screen reader hears the words before the link, the link, and the words after it.
    Widget words(String text, double order) =>
        Semantics(container: true, sortKey: OrdinalSortKey(order), label: text.trim(), child: const SizedBox.expand());
    final before = range.textBefore(sentence);
    final after = range.textAfter(sentence);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: _OverLetters(
        range: range,
        text: ExcludeSemantics(child: child),
        before: before.trim().isEmpty ? null : words(before, 0),
        after: after.trim().isEmpty ? null : words(after, 2),
        link: Pressable(
          onPressed: link.onPressed,
          keys: PressKeys.link,
          selectable: true,
          semantics: (onTap) => SemanticsProperties(
            identifier: 'link.${link.id}',
            label: link.text,
            link: true,
            linkUrl: Uri.parse(link.url),
            sortKey: const OrdinalSortKey(1),
            onTap: onTap,
          ),
          builder: (context, state) => LinkRing(focused: state.focused, child: const SizedBox.expand()),
        ),
      ),
    );
  }
}

enum _Slot { text, before, after, link }

class _OverLetters extends SlottedMultiChildRenderObjectWidget<_Slot, RenderBox> {
  const _OverLetters({required this.range, required this.text, this.before, this.after, required this.link});

  final TextRange range;
  final Widget text;
  final Widget? before;
  final Widget? after;
  final Widget link;

  @override
  Iterable<_Slot> get slots => _Slot.values;

  @override
  Widget? childForSlot(_Slot slot) => switch (slot) {
    _Slot.text => text,
    _Slot.before => before,
    _Slot.after => after,
    _Slot.link => link,
  };

  @override
  _RenderOverLetters createRenderObject(BuildContext context) => _RenderOverLetters(range);

  @override
  void updateRenderObject(BuildContext context, _RenderOverLetters box) => box.range = range;
}

class _RenderOverLetters extends RenderBox with SlottedContainerRenderObjectMixin<_Slot, RenderBox> {
  _RenderOverLetters(this._range);

  TextRange _range;
  set range(TextRange range) {
    if (range == _range) return;
    _range = range;
    markNeedsLayout();
  }

  /// The letters of the link, one box for each line.
  List<Rect> _letters = const [];

  RenderBox get _text => childForSlot(_Slot.text)!;

  @override
  void performLayout() {
    final text = _text..layout(constraints, parentUsesSize: true);
    size = text.size;
    final paragraph = paragraphIn(text)!;
    final origin = MatrixUtils.transformPoint(paragraph.getTransformTo(text), Offset.zero);
    final boxes = paragraph.getBoxesForSelection(TextSelection(baseOffset: _range.start, extentOffset: _range.end));
    _letters = [for (final box in boxes) box.toRect().shift(origin)];
    final link = _letters.isEmpty ? Rect.zero : _letters.reduce((all, box) => all.expandToInclude(box));
    for (final slot in [_Slot.before, _Slot.after]) {
      childForSlot(slot)?.layout(BoxConstraints.tight(size));
    }
    final overlay = childForSlot(_Slot.link)!..layout(BoxConstraints.tight(link.size));
    (overlay.parentData! as BoxParentData).offset = link.topLeft;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final child in children) {
      context.paintChild(child, offset + (child.parentData! as BoxParentData).offset);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final link = childForSlot(_Slot.link)!;
    // A screen reader on a touch screen presses the middle of a control. On two lines that can lie beside the letters.
    final middle = Rect.fromCenter(
      center: link.size.center((link.parentData! as BoxParentData).offset),
      width: 2,
      height: 2,
    );
    final onLink = middle.contains(position) || _letters.any((box) => box.contains(position));
    final child = onLink ? link : _text;
    return result.addWithPaintOffset(
      offset: (child.parentData! as BoxParentData).offset,
      position: position,
      hitTest: (result, at) => child.hitTest(result, position: at),
    );
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => _text.getDryLayout(constraints);

  @override
  double? computeDryBaseline(BoxConstraints constraints, TextBaseline baseline) =>
      _text.getDryBaseline(constraints, baseline);

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) => _text.getDistanceToActualBaseline(baseline);

  @override
  double computeMinIntrinsicWidth(double height) => _text.getMinIntrinsicWidth(height);

  @override
  double computeMaxIntrinsicWidth(double height) => _text.getMaxIntrinsicWidth(height);

  @override
  double computeMinIntrinsicHeight(double width) => _text.getMinIntrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) => _text.getMaxIntrinsicHeight(width);
}
