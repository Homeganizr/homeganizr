import 'package:flutter/widgets.dart';

import '../base/arcade_text.dart';
import '../theme.dart';
import '../tokens.dart';
import 'type.dart';

/// The title of a screen with its small label, its line of explanation and, on the computer, its main key.
class PageHead extends StatelessWidget {
  const PageHead(
    this.title, {
    super.key,
    this.eyebrow,
    this.sub,
    this.subLine,
    this.action,
    this.look = HeadingLook.mega,
    this.aroundTitle,
  });

  final String title;
  final String? eyebrow;
  final String? sub;

  /// In the place of [sub]: a line with a link in it.
  final Widget? subLine;

  /// Shown from 1000px only; on the phone the key is in the bottom bar.
  final Widget? action;

  /// Mega for the main screens, h1 for the editor and the other inner screens.
  final HeadingLook look;

  /// Wraps the heading alone, for a screen that moves the focus to it.
  final Widget Function(Widget heading)? aroundTitle;

  @override
  Widget build(BuildContext context) {
    final heading = Heading(title, look: look, level: 1, id: 'page');
    final titles = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (eyebrow case final eyebrow?)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: SmallLabel(eyebrow, tint: Tint.yellow),
          ),
        aroundTitle?.call(heading) ?? heading,
        if (subLine ?? (sub == null ? null : ArcadeText(sub!, style: context.type.bodyDim)) case final line?)
          Padding(padding: const EdgeInsets.only(top: 16), child: line),
      ],
    );
    if (!context.isComputer) {
      return Padding(
        padding: const EdgeInsets.only(bottom: ArcadeSpace.s5),
        child: titles,
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: ArcadeSpace.s6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        spacing: ArcadeSpace.s5,
        children: [
          Flexible(child: titles),
          if (action case final action?)
            Padding(
              padding: const EdgeInsets.only(right: ArcadeDepth.md, bottom: ArcadeDepth.md),
              child: action,
            ),
        ],
      ),
    );
  }
}
