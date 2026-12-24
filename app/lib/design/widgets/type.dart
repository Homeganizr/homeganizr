import 'package:flutter/widgets.dart';

import '../base/arcade_text.dart';
import '../theme.dart';

enum HeadingLook { mega, h1, h2, h3 }

enum Tint { none, cyan, yellow, magenta }

/// A Bungee heading. The look is separate from the [level] that a screen reader gets.
class Heading extends StatelessWidget {
  const Heading(this.text, {super.key, required this.look, this.level, this.tint = Tint.none, this.id});

  final String text;
  final HeadingLook look;

  /// 1 to 6; the level of the look when null. 0: not a heading, a text that looks like one.
  final int? level;
  final Tint tint;

  /// Its name for tests: `heading.<id>`.
  final String? id;

  @override
  Widget build(BuildContext context) {
    final type = context.type;
    final style = switch (look) {
      HeadingLook.mega => type.mega(context.windowWidth),
      HeadingLook.h1 => type.h1(context.windowWidth),
      HeadingLook.h2 => type.h2,
      HeadingLook.h3 => type.h3,
    };
    final rank =
        level ??
        switch (look) {
          HeadingLook.mega || HeadingLook.h1 => 1,
          HeadingLook.h2 => 2,
          HeadingLook.h3 => 3,
        };
    final child = ArcadeText(text, style: _tinted(context, style, tint));
    if (rank == 0) return child;
    return Semantics(
      identifier: id == null ? null : 'heading.$id',
      container: true,
      header: true,
      headingLevel: rank,
      child: child,
    );
  }
}

TextStyle _tinted(BuildContext context, TextStyle style, Tint tint) => switch (tint) {
  Tint.none => style,
  Tint.cyan => style.copyWith(color: context.colors.stateLit),
  Tint.yellow => style.copyWith(color: context.colors.labelAccent),
  Tint.magenta => style.copyWith(color: context.colors.actionFace),
};

/// The small Silkscreen cabinet label, in capitals. A screen reader gets the text as it is written.
class SmallLabel extends StatelessWidget {
  const SmallLabel(this.text, {super.key, this.tint = Tint.none, this.headingLevel, this.textAlign, this.style});

  final String text;
  final Tint tint;

  /// Makes it a heading of that level.
  final int? headingLevel;
  final TextAlign? textAlign;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final child = ArcadeText(
      text.toUpperCase(),
      semanticsLabel: text,
      textAlign: textAlign,
      style: _tinted(context, style ?? context.type.label, tint),
    );
    final level = headingLevel;
    return level == null ? child : Semantics(container: true, header: true, headingLevel: level, child: child);
  }
}

/// The HOMEGANIZR wordmark.
class Logo extends StatelessWidget {
  const Logo({super.key, this.size = 20});

  final double size;

  @override
  Widget build(BuildContext context) => ArcadeText.rich(
    TextSpan(
      children: [
        TextSpan(text: 'HOME', style: context.type.logo(size)),
        TextSpan(text: 'GANIZR', style: context.type.logoLit(size)),
      ],
    ),
    style: context.type.logo(size),
    semanticsLabel: 'Homeganizr',
  );
}
