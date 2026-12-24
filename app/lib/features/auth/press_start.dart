import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../design/design.dart';

/// "Press start" over the key, between two pointers. It blinks five times, then stays. Decoration: a screen reader does
/// not hear it.
class PressStart extends StatefulWidget {
  const PressStart(this.text, {super.key});

  final String text;

  @override
  State<PressStart> createState() => _PressStartState();
}

class _PressStartState extends State<PressStart> {
  static const _halfBlink = Duration(milliseconds: 550);
  Timer? _blink;
  bool _shown = true;

  @override
  void initState() {
    super.initState();
    _blink = Timer.periodic(_halfBlink, (timer) {
      if (timer.tick == 10) timer.cancel();
      setState(() => _shown = timer.tick.isEven);
    });
  }

  @override
  void dispose() {
    _blink?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = context.colors.actionFace;
    Widget pointer(String d) => CustomPaint(size: const Size(7.2, 5.4), painter: SvgPathPainter(d, color));
    return ExcludeSemantics(
      child: Opacity(
        opacity: _shown || context.reducedMotion ? 1 : 0,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 7.2,
          children: [
            pointer('M0 0L16 8L0 16Z'),
            Flexible(
              child: ArcadeText(
                widget.text.toUpperCase(),
                style: context.type.label.copyWith(color: color),
                textAlign: TextAlign.center,
              ),
            ),
            pointer('M16 0L0 8L16 16Z'),
          ],
        ),
      ),
    );
  }
}
