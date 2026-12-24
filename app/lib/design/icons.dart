import 'package:flutter/widgets.dart';

/// The drawn icons, on a grid of 16 by 16, from the React app's `shell/icons.tsx` and its other drawings.
enum ArcadeIcons {
  now('M1 1h14v14H1zM3 3v10h10V3zM6 6h4v4H6z', evenOdd: true),
  upcoming('M1 2h14v13H1zM3 6v7h10V6zM4 0h2v3H4zM10 0h2v3h-2z', evenOdd: true),
  tasks('M1 2h2v2H1zM5 2h10v2H5zM1 7h2v2H1zM5 7h10v2H5zM1 12h2v2H1zM5 12h10v2H5z'),
  things('M1 1h14v14H1zM3 3v4h10V3zM3 9v4h10V9zM6 4h4v2H6zM6 10h4v2H6z', evenOdd: true),
  house('M8 1l7 6h-2v8H9v-4H7v4H3V7H1z'),
  grip('M3 1h3v3H3zM10 1h3v3h-3zM3 6h3v3H3zM10 6h3v3h-3zM3 11h3v3H3zM10 11h3v3h-3z'),
  time('M1 1h14v14H1zM3 3v10h10V3zM7 4h2v4h3v2H7z', evenOdd: true),
  previous('M10 2h2v12h-2v-2H8v-2H6V6h2V4h2z'),
  next('M4 2h2v2h2v2h2v4H8v2H6v2H4z'),
  add('M6 1h4v5h5v4h-5v5H6v-5H1V6h5z'),

  /// The arrow of a key that leads back ("◄" in the React app).
  back('M12.6 3v10L2 8z'),

  /// Empties a search field.
  clear('M3.6 1L8 5.4L12.4 1L15 3.6L10.6 8L15 12.4L12.4 15L8 10.6L3.6 15L1 12.4L5.4 8L1 3.6z'),
  search('M2 2h8v2H4v6H2zM4 10h6v2H4zM10 4h2v6h-2zM12 12h2v2h-2zM10 10h2v2h-2z');

  const ArcadeIcons(this.d, {this.evenOdd = false});

  final String d;

  /// The path cuts its own holes.
  final bool evenOdd;
}

/// Draws one of the [ArcadeIcons]. Decoration: it says nothing to a screen reader.
class ArcadeIcon extends StatelessWidget {
  const ArcadeIcon(this.icon, {super.key, required this.size, required this.color});

  final ArcadeIcons icon;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: SvgPathPainter(icon.d, color, evenOdd: icon.evenOdd),
  );
}

/// Draws the path data of an SVG that uses straight lines only (M, L, H, V, Z, large or small), which all ours do.
class SvgPathPainter extends CustomPainter {
  const SvgPathPainter(this.d, this.color, {this.grid = const Size(16, 16), this.evenOdd = false});

  final String d;
  final Color color;
  final Size grid;
  final bool evenOdd;

  static final _paths = <String, Path>{};

  @override
  void paint(Canvas canvas, Size size) {
    final path = _paths[d] ??= parseSvgPath(d);
    canvas
      ..save()
      ..scale(size.width / grid.width, size.height / grid.height)
      ..drawPath(path..fillType = evenOdd ? PathFillType.evenOdd : PathFillType.nonZero, Paint()..color = color)
      ..restore();
  }

  @override
  bool shouldRepaint(SvgPathPainter old) => old.d != d || old.color != color;
}

Path parseSvgPath(String d) {
  final path = Path();
  var at = Offset.zero;
  var start = Offset.zero;
  for (final match in RegExp(r'([MmLlHhVvZz])([^MmLlHhVvZz]*)').allMatches(d)) {
    final command = match[1]!;
    final values = RegExp(r'-?\d*\.?\d+').allMatches(match[2]!).map((m) => double.parse(m[0]!)).toList();
    final from = command == command.toLowerCase() ? at : Offset.zero;
    switch (command.toLowerCase()) {
      case 'm' || 'l':
        at = from + Offset(values[0], values[1]);
        if (command.toLowerCase() == 'm') {
          start = at;
          path.moveTo(at.dx, at.dy);
        } else {
          path.lineTo(at.dx, at.dy);
        }
      case 'h':
        at = Offset(from.dx + values[0], at.dy);
        path.lineTo(at.dx, at.dy);
      case 'v':
        at = Offset(at.dx, from.dy + values[0]);
        path.lineTo(at.dx, at.dy);
      case 'z':
        path.close();
        at = start;
    }
  }
  return path;
}
