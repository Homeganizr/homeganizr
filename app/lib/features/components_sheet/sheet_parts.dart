import 'package:flutter/widgets.dart';

import '../../design/design.dart';

/// One part of the sheet: a heading, a line that explains it, and the samples.
class Spec extends StatelessWidget {
  const Spec({super.key, required this.id, required this.title, required this.note, required this.children});

  final String id;
  final String title;
  final String note;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ExplainedHeader(title, text: note, id: id),
      ...children,
    ],
  );
}

/// A small heading between two samples of a part.
class Sub extends StatelessWidget {
  const Sub(this.text, {super.key, this.first = false});

  /// It comes right under the head of its part, whose own margin counts.
  final bool first;

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(top: first ? ArcadeSpace.s5 - ArcadeSpace.s4 : ArcadeSpace.s5, bottom: ArcadeSpace.s3),
    child: SmallLabel(text, headingLevel: 3),
  );
}

/// The frame around samples. [onPage] shows them on the page's surface instead of a card's.
class Specimen extends StatelessWidget {
  const Specimen({super.key, required this.child, this.onPage = false, this.after = false, this.maxWidth});

  final Widget child;
  final bool onPage;

  /// It comes right after another one.
  final bool after;
  final double? maxWidth;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.only(top: after ? 14 : 0),
    alignment: maxWidth == null ? null : Alignment.centerLeft,
    child: Face(
      maxWidth: maxWidth ?? double.infinity,
      look: FaceLook(
        face: onPage ? context.colors.surfacePage : context.colors.surfaceCard,
        edge: context.colors.borderLine,
        radius: ArcadeRadius.md,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      child: child,
    ),
  );
}

/// Samples side by side, each with the name of its state under it. A sample is never narrower than its content.
class States extends StatelessWidget {
  const States({super.key, required this.children, this.cell = 138});

  final List<(String, Widget)> children;
  final double cell;

  @override
  Widget build(BuildContext context) => FlexWrap(
    columnGap: 14,
    rowGap: 22,
    align: CrossAxisAlignment.end,
    children: [
      for (final (label, child) in children)
        FlexItem(
          basis: cell,
          grow: true,
          keepContent: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 50),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(2, 2, 8, 6),
                  child: Align(alignment: Alignment.centerLeft, widthFactor: 1, heightFactor: 1, child: child),
                ),
              ),
              SmallLabel(label),
            ],
          ),
        ),
    ],
  );
}

/// One column on a phone, two from 640px.
class TwoColumns extends StatelessWidget {
  const TwoColumns({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SampleGrid(columns: context.isWide ? 2 : 1, gap: 14, children: children);
}

/// Equal columns, the cells of a row at the same top.
class SampleGrid extends StatelessWidget {
  const SampleGrid({
    super.key,
    required this.columns,
    required this.gap,
    required this.children,
    this.rowGap,
    this.stretch = false,
  });

  final int columns;
  final double gap;
  final double? rowGap;
  final bool stretch;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    Widget row(int from) {
      final row = Row(
        crossAxisAlignment: stretch ? CrossAxisAlignment.stretch : CrossAxisAlignment.start,
        spacing: gap,
        children: [
          for (var i = from; i < from + columns; i++)
            Expanded(child: i < children.length ? children[i] : const SizedBox.shrink()),
        ],
      );
      return stretch ? IntrinsicHeight(child: row) : row;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: rowGap ?? gap,
      children: [for (var from = 0; from < children.length; from += columns) row(from)],
    );
  }
}

/// A colour role and its value.
class Swatch extends StatelessWidget {
  const Swatch(this.token, {super.key});

  final String token;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = colors.byCssName[token]!;
    int channel(double value) => (value * 255).round();
    return Face(
      look: FaceLook(face: colors.surfaceCard, edge: colors.borderLine, radius: ArcadeRadius.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: 54, child: ColoredBox(color: color)),
          SizedBox(height: 2, child: ColoredBox(color: colors.borderLine)),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ArcadeText(token, style: context.type.text(14, bold: true)),
                ArcadeText(
                  'rgb(${channel(color.r)}, ${channel(color.g)}, ${channel(color.b)})',
                  style: context.type.pixel(11, height: 24 / 11, spacing: 0),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class Swatches extends StatelessWidget {
  const Swatches(this.tokens, {super.key, required this.width});

  final List<String> tokens;

  /// The width that they have.
  final double width;

  @override
  Widget build(BuildContext context) => SampleGrid(
    columns: ((width + 12) / 152).floor().clamp(1, tokens.length > 12 ? tokens.length : 12),
    gap: 12,
    children: [for (final token in tokens) Swatch(token)],
  );
}

/// A type style: its name, and a text in it.
class TypeRow extends StatelessWidget {
  const TypeRow(this.name, {super.key, required this.child});

  final String name;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: context.isComputer
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                spacing: 24,
                children: [
                  SizedBox(width: 200, child: SmallLabel(name)),
                  Expanded(child: child),
                ],
              )
            : Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 6, children: [SmallLabel(name), child]),
      ),
      const DashedRule(),
    ],
  );
}
