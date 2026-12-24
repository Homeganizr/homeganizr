import 'package:flutter/widgets.dart';

import '../base/arcade_text.dart';
import '../theme.dart';
import '../tokens.dart';
import 'type.dart';

/// A cyan heading over a rule, with an optional small note on the right.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.note, this.level = 2, this.id, this.aroundTitle});

  final String title;

  /// "Wednesday".
  final String? note;
  final int level;

  /// Its name for tests: `heading.<id>`.
  final String? id;

  /// Wraps the heading alone, for a screen that moves the focus to it.
  final Widget Function(Widget heading)? aroundTitle;

  @override
  Widget build(BuildContext context) {
    // Both keep their width while they fit. When they do not, each gives up a share of its own width.
    final titleWidth = naturalWidth(context, title, context.type.h2);
    final noteWidth = naturalWidth(context, (note ?? '').toUpperCase(), context.type.label);
    final heading = Heading(title, look: HeadingLook.h2, level: level, tint: Tint.cyan, id: id);
    return Container(
      margin: const EdgeInsets.only(bottom: ArcadeSpace.s3),
      padding: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: context.colors.borderLine, width: 2)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        spacing: ArcadeSpace.s3,
        children: [
          Flexible(flex: titleWidth.ceil() + 1, child: aroundTitle?.call(heading) ?? heading),
          if (note case final note?)
            Flexible(
              flex: noteWidth.ceil() + 1,
              child: SmallLabel(note, textAlign: TextAlign.right),
            ),
        ],
      ),
    );
  }
}

/// A heading over a rule, with a line of explanation under it: the head of a part of the component sheet.
class ExplainedHeader extends StatelessWidget {
  const ExplainedHeader(this.title, {super.key, required this.text, this.id});

  final String title;
  final String text;
  final String? id;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: ArcadeSpace.s4),
    padding: const EdgeInsets.only(bottom: 8),
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: context.colors.borderLine, width: 2)),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Heading(title, look: HeadingLook.h2, tint: Tint.cyan, id: id),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 434),
          child: ArcadeText(text, style: context.type.small),
        ),
      ],
    ),
  );
}
