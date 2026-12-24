import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../base/page_text.dart';
import '../theme.dart';

/// The page's surface: near-black indigo with a faint grid of 32px. The grid moves with the page that scrolls in it.
///
/// It also lets the texts of the page be selected, as a browser does. Put one around the content of a screen.
class PageGrid extends StatefulWidget {
  const PageGrid({super.key, this.selectable = true, required this.child});

  /// False where no overlay stands above it: the menu of a selection needs one.
  final bool selectable;
  final Widget child;

  @override
  State<PageGrid> createState() => _PageGridState();
}

class _PageGridState extends State<PageGrid> {
  final _scrolled = ValueNotifier<double>(0);

  final _text = PageTextFocus();

  Timer? _looking;

  @override
  void initState() {
    super.initState();
    if (kIsWeb && widget.selectable) _looking = Timer.periodic(const Duration(milliseconds: 50), _dropNamelessStop);
  }

  /// In a browser, [SelectionArea] lays an element of the browser under the page, for the menu of the right button. It
  /// would be the first stop of Tab and of a screen reader, without a name and as large as the window. The menu works
  /// without focus. The element comes a moment after the page.
  void _dropNamelessStop(Timer timer) {
    for (final node in _text.descendants) {
      final view = node.context?.findAncestorWidgetOfExactType<HtmlElementView>();
      if (view == null) continue;
      node.canRequestFocus = false;
      timer.cancel();
      return;
    }
    if (timer.tick == 40) timer.cancel();
  }

  @override
  void dispose() {
    _looking?.cancel();
    _text.dispose();
    _scrolled.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _GridPainter(context.colors.surfacePage, context.colors.surfaceGridLine, _scrolled),
    child: NotificationListener<ScrollUpdateNotification>(
      onNotification: (notification) {
        if (notification.depth == 0 && notification.metrics.axis == Axis.vertical) {
          _scrolled.value = notification.metrics.pixels;
        }
        return false;
      },
      child: widget.selectable ? SelectionArea(focusNode: _text, child: widget.child) : widget.child,
    ),
  );
}

class _GridPainter extends CustomPainter {
  _GridPainter(this.surface, this.line, this.scrolled) : super(repaint: scrolled);

  final Color surface;
  final Color line;
  final ValueNotifier<double> scrolled;

  static const double _step = 32;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..drawRect(Offset.zero & size, Paint()..color = surface);
    final paint = Paint()..color = line;
    for (var y = -(scrolled.value % _step); y < size.height; y += _step) {
      canvas.drawRect(Rect.fromLTWH(0, y, size.width, 1), paint);
    }
    for (var x = 0.0; x < size.width; x += _step) {
      canvas.drawRect(Rect.fromLTWH(x, 0, 1, size.height), paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GridPainter old) => old.surface != surface || old.line != line;
}
