import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../theme.dart';
import '../tokens.dart';
import 'css_transition.dart';

/// One CSS `box-shadow`: a hard slab when [blur] is 0, a soft glow otherwise, a bevel or a sunk edge when [inset].
@immutable
class CssShadow {
  const CssShadow(this.offset, this.color, {this.blur = 0, this.inset = false});

  /// The hard slab, [depth] to the right and down.
  CssShadow.slab(double depth, Color color) : this(Offset(depth, depth), color);

  /// The light strip along the top of a key.
  const CssShadow.bevel(Color color) : this(const Offset(0, 2), color, inset: true);

  /// The soft glow of a lit state.
  const CssShadow.glow(Color color) : this(Offset.zero, color, blur: 14);

  final Offset offset;
  final Color color;
  final double blur;
  final bool inset;

  static CssShadow _lerp(CssShadow a, CssShadow b, double t) => CssShadow(
    Offset.lerp(a.offset, b.offset, t)!,
    Color.lerp(a.color, b.color, t)!,
    blur: ui.lerpDouble(a.blur, b.blur, t)!,
    inset: a.inset,
  );

  CssShadow get _absent => CssShadow(Offset.zero, color.withValues(alpha: 0), inset: inset);

  /// How a browser goes from one list to another: pair by pair, the missing ones from nothing. When an inset shadow
  /// meets an outer one, it does not blend at all: the new list shows at once.
  static List<CssShadow> lerpList(List<CssShadow> a, List<CssShadow> b, double t) {
    final length = math.max(a.length, b.length);
    final out = <CssShadow>[];
    for (var i = 0; i < length; i++) {
      final from = i < a.length ? a[i] : b[i]._absent;
      final to = i < b.length ? b[i] : a[i]._absent;
      if (from.inset != to.inset) return b;
      out.add(_lerp(from, to, t));
    }
    return out;
  }

  @override
  bool operator ==(Object other) =>
      other is CssShadow &&
      other.offset == offset &&
      other.color == color &&
      other.blur == blur &&
      other.inset == inset;

  @override
  int get hashCode => Object.hash(offset, color, blur, inset);
}

/// The look of a box: its face, its edge, how deep it stands and where it has moved to.
@immutable
class FaceLook {
  const FaceLook({
    required this.face,
    required this.edge,
    this.edgeWidth = 2,
    this.dashed = false,
    this.radius = ArcadeRadius.sm,
    this.shadows = const [],
    this.shift = Offset.zero,
  });

  final Color face;
  final Color edge;
  final double edgeWidth;
  final bool dashed;
  final double radius;
  final List<CssShadow> shadows;

  /// How far the box has moved from its place. The slab gets shorter by as much, so its far edge does not move.
  final Offset shift;

  FaceLook copyWith({Color? face, Color? edge, List<CssShadow>? shadows, Offset? shift}) => FaceLook(
    face: face ?? this.face,
    edge: edge ?? this.edge,
    edgeWidth: edgeWidth,
    dashed: dashed,
    radius: radius,
    shadows: shadows ?? this.shadows,
    shift: shift ?? this.shift,
  );
}

/// How long each part of a [Face] takes to change. Colours change at once unless a duration is given.
@immutable
class FaceMotion {
  const FaceMotion({
    this.shift = ArcadeMotion.press,
    this.shadows = ArcadeMotion.press,
    this.colors = Duration.zero,
    this.edge = Duration.zero,
    this.curve = Curves.easeOut,
  });

  final Duration shift;
  final Duration shadows;
  final Duration colors;
  final Duration edge;

  /// The curve of the movement and the depth. Colours use the CSS default, `ease`.
  final Curve curve;
}

/// A box of the design: a flat face with a hard edge, on a slab, sunk or lit. Every key, well and card is one.
///
/// It animates to a new [look] as the CSS does. It has no behaviour; [Pressable] has.
class Face extends StatefulWidget {
  const Face({
    super.key,
    required this.look,
    this.motion = const FaceMotion(),
    this.ringed = false,
    this.padding = EdgeInsets.zero,
    this.minWidth = 0,
    this.minHeight = 0,
    this.maxWidth = double.infinity,
    this.child,
  });

  final FaceLook look;
  final FaceMotion motion;

  /// Draws the yellow focus ring, 3px wide and 3px away.
  final bool ringed;

  /// Inside the edge.
  final EdgeInsets padding;

  /// These count the edge, as `box-sizing: border-box` does.
  final double minWidth;
  final double minHeight;
  final double maxWidth;
  final Widget? child;

  @override
  State<Face> createState() => _FaceState();
}

class _FaceState extends State<Face> with TickerProviderStateMixin {
  late final CssTransition<Offset> _shift;
  late final CssTransition<List<CssShadow>> _shadows;
  late final CssTransition<Color> _face;
  late final CssTransition<Color> _edge;

  @override
  void initState() {
    super.initState();
    void tick() => setState(() {});
    final look = widget.look;
    _shift = CssTransition(vsync: this, value: look.shift, lerp: (a, b, t) => Offset.lerp(a, b, t)!, onTick: tick);
    _shadows = CssTransition(
      vsync: this,
      value: look.shadows,
      lerp: CssShadow.lerpList,
      onTick: tick,
      same: listEquals<CssShadow>,
    );
    _face = CssTransition(vsync: this, value: look.face, lerp: (a, b, t) => Color.lerp(a, b, t)!, onTick: tick);
    _edge = CssTransition(vsync: this, value: look.edge, lerp: (a, b, t) => Color.lerp(a, b, t)!, onTick: tick);
  }

  @override
  void didUpdateWidget(Face old) {
    super.didUpdateWidget(old);
    final look = widget.look;
    final motion = widget.motion;
    // With reduced motion the change is there, and it is instant: a press is feedback, not decoration.
    Duration of(Duration duration) => context.reducedMotion ? Duration.zero : duration;
    _shift.to(look.shift, duration: of(motion.shift), curve: motion.curve);
    _shadows.to(look.shadows, duration: of(motion.shadows), curve: motion.curve);
    _face.to(look.face, duration: of(motion.colors), curve: Curves.ease);
    _edge.to(look.edge, duration: of(motion.edge), curve: Curves.ease);
  }

  @override
  void dispose() {
    _shift.dispose();
    _shadows.dispose();
    _face.dispose();
    _edge.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final look = widget.look;
    return Transform.translate(
      offset: _shift.value,
      child: CustomPaint(
        painter: FacePainter(
          look.copyWith(face: _face.value, edge: _edge.value, shadows: _shadows.value),
          ring: widget.ringed ? context.colors.focusRing : null,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: widget.minWidth,
            minHeight: widget.minHeight,
            maxWidth: widget.maxWidth,
          ),
          child: Padding(padding: widget.padding + EdgeInsets.all(look.edgeWidth), child: widget.child),
        ),
      ),
    );
  }
}

/// Draws a [FaceLook] as a browser draws the same CSS.
class FacePainter extends CustomPainter {
  const FacePainter(this.look, {this.ring});

  final FaceLook look;
  final Color? ring;

  static const double _ringWidth = 3;
  static const double _ringGap = 3;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    final outer = RRect.fromRectAndRadius(box, Radius.circular(look.radius));
    final innerRadius = math.max(0.0, look.radius - look.edgeWidth);
    final inner = RRect.fromRectAndRadius(box.deflate(look.edgeWidth), Radius.circular(innerRadius));

    for (final shadow in look.shadows.reversed.where((s) => !s.inset)) {
      if (shadow.offset == Offset.zero && shadow.blur == 0) continue;
      final paint = Paint()..color = shadow.color;
      // A browser's blur of 14px is a Gaussian of 7px.
      if (shadow.blur > 0) paint.maskFilter = MaskFilter.blur(BlurStyle.normal, shadow.blur / 2);
      canvas.drawRRect(outer.shift(shadow.offset), paint);
    }
    if (look.face.a > 0) canvas.drawRRect(outer, Paint()..color = look.face);
    for (final shadow in look.shadows.reversed.where((s) => s.inset)) {
      if (shadow.offset == Offset.zero) continue;
      final path = Path()
        ..fillType = PathFillType.evenOdd
        ..addRRect(inner)
        ..addRRect(inner.shift(shadow.offset));
      canvas
        ..save()
        ..clipRRect(inner)
        ..drawPath(path, Paint()..color = shadow.color)
        ..restore();
    }
    if (look.edgeWidth > 0 && look.edge.a > 0) {
      if (look.dashed) {
        canvas
          ..save()
          ..clipRRect(outer);
        paintDashedSides(canvas, box, look.edge, look.edgeWidth);
        canvas.restore();
      } else {
        canvas.drawDRRect(outer, inner, Paint()..color = look.edge);
      }
    }
    if (ring case final color?) {
      canvas.drawDRRect(
        RRect.fromRectAndRadius(
          box.inflate(_ringGap + _ringWidth),
          Radius.circular(look.radius + _ringGap + _ringWidth),
        ),
        RRect.fromRectAndRadius(box.inflate(_ringGap), Radius.circular(look.radius + _ringGap)),
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(FacePainter old) => old.look != look || old.ring != ring;
}

/// The four sides of a dashed edge. Each side starts and ends with a dash.
void paintDashedSides(Canvas canvas, Rect box, Color color, double width) {
  paintDashes(canvas, box.topLeft, box.width, color, width);
  paintDashes(canvas, Offset(box.left, box.bottom - width), box.width, color, width);
  paintDashes(canvas, box.topLeft, box.height, color, width, vertical: true);
  paintDashes(canvas, Offset(box.right - width, box.top), box.height, color, width, vertical: true);
}

/// One dashed line, with the dashes a browser gives it: three widths long, about two widths apart, the gaps fitted so
/// that the line ends with a dash.
void paintDashes(Canvas canvas, Offset at, double length, Color color, double width, {bool vertical = false}) {
  final dash = width * 3;
  final wanted = width * 2;
  final paint = Paint()..color = color;
  final few = math.max(1, ((length + wanted) / (dash + wanted)).floor());
  double gapOf(int count) => count < 2 ? double.infinity : (length - count * dash) / (count - 1);
  final manyGap = gapOf(few + 1);
  final gap = manyGap <= 0 || (gapOf(few) - wanted).abs() < (manyGap - wanted).abs() ? gapOf(few) : manyGap;
  for (var x = 0.0; x < length; x += dash + gap) {
    final run = math.min(dash, length - x);
    canvas.drawRect(
      vertical ? Rect.fromLTWH(at.dx, at.dy + x, width, run) : at + Offset(x, 0) & Size(run, width),
      paint,
    );
  }
}

/// A dashed rule between two parts of a box.
class DashedRule extends StatelessWidget {
  const DashedRule({super.key});

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _RulePainter(context.colors.borderLine),
    child: const SizedBox(width: double.infinity, height: 2),
  );
}

class _RulePainter extends CustomPainter {
  const _RulePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) => paintDashes(canvas, Offset.zero, size.width, color, 2);

  @override
  bool shouldRepaint(_RulePainter old) => old.color != color;
}
