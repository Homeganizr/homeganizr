import 'package:flutter/widgets.dart';

import '../base/arcade_text.dart';
import '../base/face.dart';
import '../theme.dart';
import '../tokens.dart';
import 'type.dart';

/// A numbered part of a screen: a lit number, a heading and what is in it, on the card surface.
class Panel extends StatelessWidget {
  const Panel({super.key, required this.id, required this.number, required this.title, required this.child});

  /// Its heading's name for tests: `heading.<id>`.
  final String id;

  /// 1 is drawn as "01".
  final int number;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Face(
      look: FaceLook(face: colors.surfaceCard, edge: colors.borderLine, radius: ArcadeRadius.md),
      padding: context.isWide ? const EdgeInsets.fromLTRB(22, 22, 22, 24) : const EdgeInsets.fromLTRB(16, 18, 16, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: ArcadeSpace.s4),
            child: Row(
              spacing: 10,
              children: [
                ExcludeSemantics(
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 30, minHeight: 24),
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    color: colors.stateLit,
                    child: Align(
                      widthFactor: 1,
                      heightFactor: 1,
                      child: ArcadeText(
                        '$number'.padLeft(2, '0'),
                        style: context.type.pixel(12, height: 1.5, spacing: 0, bold: true, color: colors.textOnLit),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Heading(title, look: HeadingLook.h3, level: 2, id: id),
                ),
              ],
            ),
          ),
          child,
        ],
      ),
    );
  }
}
