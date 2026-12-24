import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../theme.dart';

/// The magenta floor that runs to the horizon, at the foot of the rail and of the screens before sign-in. Straight lines
/// only. It fills the width that it has. Decoration: a screen reader gets nothing of it.
class SynthwaveFloor extends StatelessWidget {
  const SynthwaveFloor({super.key, this.height = 130, required this.fade});

  final double height;

  /// What lies above the floor: its far end fades into this colour.
  final Color fade;

  @override
  Widget build(BuildContext context) => ClipRect(
    child: CustomPaint(
      painter: _FloorPainter(context.colors.actionFace, fade),
      child: SizedBox(width: double.infinity, height: height),
    ),
  );
}

/// The CSS: a plane of 220% by 260% of the box, from its top edge, turned by 68 degrees around that edge and seen from
/// 260px. Its lines are 2px wide, every 36px.
class _FloorPainter extends CustomPainter {
  const _FloorPainter(this.line, this.fade);

  final Color line;
  final Color fade;

  static const _distance = 260.0;
  static const _step = 36.0;

  /// At the size of the sign-in on a computer, a browser draws the lines over the fade: they stay bright to the horizon.
  static const _bright = 180.0;
  static const _turn = 68 * math.pi / 180;

  @override
  void paint(Canvas canvas, Size size) {
    final plane = Size(size.width * 2.2, size.height * 2.6);
    // `perspective` looks at the middle of the box, `transform-origin` is the middle of the plane's top edge.
    final transform = Matrix4.translationValues(size.width / 2, size.height / 2, 0)
      ..multiply(Matrix4.identity()..setEntry(3, 2, -1 / _distance))
      ..translateByDouble(0, -size.height / 2, 0, 1)
      ..rotateX(_turn)
      // A browser puts the left edge of the plane on a whole pixel.
      ..translateByDouble((size.width / 2 - plane.width / 2).roundToDouble() - size.width / 2, 0, 0, 1);
    final paint = Paint()..color = line.withValues(alpha: 0.55);
    // One shape for both directions: where two lines cross, the colour stays the same.
    final lines = Path()..fillType = PathFillType.nonZero;
    for (var y = 0.0; y < plane.height; y += _step) {
      lines.addRect(Rect.fromLTWH(0, y, plane.width, 2));
    }
    for (var x = 0.0; x < plane.width; x += _step) {
      lines.addRect(Rect.fromLTWH(x, 0, 2, plane.height));
    }
    void draw() => canvas
      ..save()
      ..transform(transform.storage)
      ..drawPath(lines, paint)
      ..restore();
    final bright = size.height >= _bright;
    if (!bright) draw();
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [fade, fade.withValues(alpha: 0)],
          stops: const [0, 0.7],
        ).createShader(Offset.zero & size),
    );
    if (bright) draw();
  }

  @override
  bool shouldRepaint(_FloorPainter old) => old.line != line || old.fade != fade;
}
