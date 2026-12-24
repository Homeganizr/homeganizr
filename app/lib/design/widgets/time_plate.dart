import 'package:flutter/widgets.dart';

import '../base/arcade_text.dart';
import '../base/face.dart';
import '../icons.dart';
import '../theme.dart';

/// The small flat plate that shows a task's time of day: yellow pixel type on a sunk well. One look for every time,
/// whether it has passed or not: the clock never changes it.
class TimePlate extends StatelessWidget {
  const TimePlate(this.label, {super.key, this.semanticLabel});

  /// The time in the member's format, "8:30 AM".
  final String label;

  /// With the word before it: "At 8:30 AM".
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      label: semanticLabel ?? label,
      excludeSemantics: true,
      child: Face(
        look: FaceLook(face: colors.surfaceWell, edge: colors.borderKey),
        padding: const EdgeInsets.fromLTRB(6, 3, 8, 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            ArcadeIcon(ArcadeIcons.time, size: 12, color: colors.labelAccent),
            Flexible(
              child: ArcadeText(
                label,
                style: context.type.pixel(
                  13,
                  height: 1.2,
                  spacing: 0.04,
                  color: colors.labelAccent,
                  bold: true,
                  tabular: true,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
