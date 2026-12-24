import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import '../base/face.dart';
import '../base/pressable.dart';
import '../theme.dart';
import '../tokens.dart';

/// The complete control: a raised square key. Done means that it stays pressed in and lit.
///
/// It takes 44 by 44, which is its touch target. The key that is drawn is 32 by 32, 4px from the top and the left.
class ArcadeCheckbox extends StatelessWidget {
  const ArcadeCheckbox({
    super.key,
    required this.id,
    required this.label,
    required this.checked,
    required this.onChanged,
    this.busy = false,
    this.focusNode,
    this.skipTraversal = false,
    this.ignoreSecondClick = false,
    this.preview,
  });

  /// The side of the touch target, and of this widget.
  static const double extent = 44;

  /// From the edge of the widget to the drawn key.
  static const double inset = 4;

  /// Its name for tests: `checkbox.<id>`.
  final String id;

  /// What a screen reader says, for example "Done: Water the plants". It is not shown.
  final String label;
  final bool checked;

  /// Null: disabled.
  final ValueChanged<bool>? onChanged;
  final bool busy;
  final FocusNode? focusNode;
  final bool skipTraversal;
  final bool ignoreSecondClick;
  final PreviewState? preview;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final off = onChanged == null || busy;
    return Pressable(
      onPressed: onChanged == null ? null : () => onChanged!(!checked),
      busy: busy,
      keys: PressKeys.toggle,
      focusNode: focusNode,
      skipTraversal: skipTraversal,
      ignoreSecondClick: ignoreSecondClick,
      preview: preview,
      semantics: (onTap) =>
          SemanticsProperties(identifier: 'checkbox.$id', label: label, checked: checked, enabled: !off, onTap: onTap),
      builder: (context, state) {
        const down = Offset(ArcadeDepth.sm, ArcadeDepth.sm);
        final look = off
            ? FaceLook(face: colors.surfaceCard, edge: colors.borderLine, shift: down)
            : checked
            ? FaceLook(
                face: colors.stateLit,
                edge: colors.stateLit,
                shift: down,
                // Held down, it goes dark for that moment.
                shadows: [if (!state.pressed) CssShadow.glow(colors.stateGlow)],
              )
            : FaceLook(
                face: colors.surfaceCard,
                edge: colors.stateLit,
                shift: state.pressed
                    ? down
                    : state.hovered
                    ? const Offset(-1, -1)
                    : Offset.zero,
                shadows: [
                  CssShadow.slab(
                    state.pressed
                        ? 0
                        : state.hovered
                        ? ArcadeDepth.sm + 1
                        : ArcadeDepth.sm,
                    colors.stateSlab,
                  ),
                ],
              );
        return SizedBox.square(
          dimension: extent,
          child: Align(
            alignment: Alignment.topLeft,
            child: Padding(
              padding: const EdgeInsets.only(left: inset, top: inset),
              child: Face(
                look: look,
                motion: const FaceMotion(colors: ArcadeMotion.press),
                ringed: state.focused,
                child: SizedBox.square(
                  dimension: 28,
                  child: checked ? CustomPaint(painter: _Tick(colors.textOnLit)) : null,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The chunky tick, 5px inside the edge.
class _Tick extends CustomPainter {
  const _Tick(this.color);

  final Color color;

  static const _points = [
    Offset(0, 0.52),
    Offset(0.16, 0.36),
    Offset(0.38, 0.58),
    Offset(0.84, 0.10),
    Offset(1, 0.26),
    Offset(0.38, 0.92),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final box = (Offset.zero & size).deflate(5);
    canvas.drawPath(
      Path()..addPolygon([for (final p in _points) box.topLeft + Offset(p.dx * box.width, p.dy * box.height)], true),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_Tick old) => old.color != color;
}
