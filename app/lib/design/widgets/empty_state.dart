import 'package:flutter/widgets.dart';

import '../base/arcade_text.dart';
import '../base/face.dart';
import '../base/max_width.dart';
import '../icons.dart';
import '../theme.dart';
import '../tokens.dart';

/// Neutral and warm. It says what is not there and offers a way back; it never congratulates or counts.
class EmptyState extends StatelessWidget {
  const EmptyState(this.title, {super.key, this.text, this.icon, this.action, this.page = false});

  final String title;
  final String? text;
  final ArcadeIcons? icon;

  /// A way back, for example a "Show everything" key.
  final Widget? action;

  /// For a whole page: on the card surface, with more room.
  final bool page;

  static const double _gap = 6;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Face(
      look: FaceLook(
        face: page ? colors.surfaceCard : colors.none,
        edge: colors.borderKey,
        dashed: true,
        radius: ArcadeRadius.md,
      ),
      padding: page
          ? const EdgeInsets.fromLTRB(20, 40, 20, 36 - _gap)
          : const EdgeInsets.fromLTRB(18, 26, 18, 24 - _gap),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: _gap,
          // In a box taller than its content, each part gets the same share of the room after it.
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            if (icon case final icon?)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: ArcadeIcon(icon, size: 40, color: colors.stateLit),
              ),
            ArcadeText(
              title,
              style: context.type.display(18, height: 1.2, color: colors.stateLit),
              textAlign: TextAlign.center,
            ),
            if (text case final text?)
              MaxWidth(
                288,
                child: ArcadeText(text, style: context.type.bodyDim, textAlign: TextAlign.center),
              ),
            if (action case final action?)
              Padding(
                padding: const EdgeInsets.only(top: 10, right: ArcadeDepth.sm),
                child: action,
              ),
            // The share after the last part. The gap before it stands in for a part of the padding.
            const SizedBox.shrink(),
          ],
        ),
      ),
    );
  }
}
