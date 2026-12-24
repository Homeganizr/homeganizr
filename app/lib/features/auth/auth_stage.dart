import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../core/l10n/l10n.dart';
import '../../design/design.dart';

/// The stage of the screens before sign-in: the wordmark, the half-set sun and the synthwave floor, all decoration but
/// for the words. On a phone it is a low band, so that the form reaches the first screen; it is lower still on a short
/// phone. [compact] makes it a strip with the wordmark alone there, and so does a phone held on its side: the full stage
/// would fill its window and leave the form below, out of sight.
class AuthStage extends StatelessWidget {
  const AuthStage({super.key, required this.compact});

  final bool compact;

  /// No phone on its side is taller, and every tablet is.
  static const _low = 480;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isLow = context.isWide && !context.isComputer && MediaQuery.sizeOf(context).height <= _low;
    final isStrip = isLow || (compact && !context.isWide);
    final edge = BorderSide(color: colors.borderLine, width: 2);
    return Container(
      clipBehavior: Clip.hardEdge,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [colors.surfaceWell, colors.surfaceCard],
        ),
        border: context.isComputer ? Border(right: edge) : Border(bottom: edge),
      ),
      child: isStrip
          ? Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                (isLow ? 16 : 50) + MediaQuery.paddingOf(context).top,
                20,
                isLow ? 18 : 26,
              ),
              child: const _Wordmark(size: 28, near: 2, far: 4),
            )
          : CustomPaint(
              painter: _StarsPainter(colors),
              child: context.isWide ? const _FullStage() : const _SunsetBand(),
            ),
    );
  }
}

/// From 640px. On the computer it fills the height of the page: the words in the middle, the floor at the foot.
class _FullStage extends StatelessWidget {
  const _FullStage();

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final isComputer = context.isComputer;
    final words = [
      SmallLabel(texts.screensSignInEyebrow, tint: Tint.yellow, textAlign: TextAlign.center),
      const SizedBox(height: 14),
      _Wordmark(size: (19.2 + 0.054 * context.windowWidth).clamp(36, 84)),
      const SizedBox(height: 18),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: ArcadeText(texts.screensSignInTagline, style: context.type.bodyDim, textAlign: TextAlign.center),
      ),
    ];
    return Column(
      children: [
        SizedBox(height: MediaQuery.paddingOf(context).top + (isComputer ? 48 : 34)),
        if (isComputer) const Spacer(),
        ...words,
        if (isComputer) const Spacer(),
        SizedBox(height: isComputer ? 40 : 18),
        _Sun(width: isComputer ? 320 : 190),
        SynthwaveFloor(height: isComputer ? 180 : 96, fade: context.colors.surfacePage),
      ],
    );
  }
}

/// On a phone: the sun half set behind the wordmark, cut by a magenta horizon.
class _SunsetBand extends StatelessWidget {
  const _SunsetBand();

  /// On a phone no taller than this, the note of a refusal and the whole "Sign in" key fit only under a lower band.
  static const _short = 680;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final short = MediaQuery.sizeOf(context).height <= _short;
    final top = MediaQuery.paddingOf(context).top;
    return SizedBox(
      // The edge below takes 2px of it.
      height: top + (short ? 150 : 198),
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: short ? 132 : 160,
            child: const Stack(
              alignment: Alignment.topCenter,
              children: [Positioned(top: 6, child: Opacity(opacity: 0.6, child: _Sun(width: 230)))],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: short ? 20 : 48,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.surfaceCard,
                border: Border(top: BorderSide(color: colors.actionFace, width: 2)),
              ),
              child: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: SynthwaveFloor(height: short ? 18 : 46, fade: colors.surfacePage),
              ),
            ),
          ),
          Positioned(
            top: top + (short ? 18 : 34),
            child: _Wordmark(size: math.min(40, context.windowWidth * 0.11), overSun: true),
          ),
        ],
      ),
    );
  }
}

/// HOMEGANIZR on two hard slabs. As [Logo], it does not grow with the text of a phone.
class _Wordmark extends StatelessWidget {
  const _Wordmark({required this.size, this.near = 3, double? far, this.overSun = false})
    : far = far ?? (overSun ? 5 : 6);

  final double size;

  /// How far each slab stands out.
  final double near;
  final double far;

  /// The first slab is dark, so that the letters stand out from the sun.
  final bool overSun;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    TextStyle style(Color ink, Color nearSlab, Color farSlab) => context.type.display(
      size,
      height: 0.95,
      spacing: 0.01,
      color: ink,
      // The first is the lowest, the other way round from CSS.
      shadows: [
        Shadow(offset: Offset(far, far), color: farSlab),
        Shadow(offset: Offset(near, near), color: nearSlab),
      ],
    );
    final home = overSun
        ? style(colors.textStrong, colors.surfaceWell, colors.actionSlab)
        : style(colors.textStrong, colors.actionFace, colors.stateSlab);
    final ganizr = overSun
        ? style(colors.stateLit, colors.surfaceWell, colors.stateSlab)
        : style(colors.stateLit, colors.stateSlab, colors.actionSlab);
    return MediaQuery.withNoTextScaling(
      child: ArcadeText.rich(
        TextSpan(
          children: [
            TextSpan(text: 'HOME', style: home),
            TextSpan(text: 'GANIZR', style: ganizr),
          ],
        ),
        style: home,
        semanticsLabel: 'Homeganizr',
        textAlign: TextAlign.center,
      ),
    );
  }
}

/// The half-set sun, in rows of square pixels on a grid of 32 by 14.
class _Sun extends StatelessWidget {
  const _Sun({required this.width});

  final double width;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(width, width * 14 / 32),
    painter: _SunPainter(context.colors.labelAccent, context.colors.actionFace),
  );
}

class _SunPainter extends CustomPainter {
  const _SunPainter(this.top, this.bottom);

  final Color top;
  final Color bottom;

  /// Each row as (x, y, width).
  static const _rows = [
    (12, 0, 8),
    (9, 1, 14),
    (7, 2, 18),
    (6, 3, 20),
    (5, 4, 22),
    (4, 5, 24),
    (3, 6, 26),
    (2, 7, 28),
    (2, 8, 28),
    (1, 10, 30),
    (0, 13, 32),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final pixel = size.width / 32;
    for (final (x, y, width) in _rows) {
      final row = Rect.fromLTWH(x * pixel, y * pixel, width * pixel, pixel);
      // Each row goes through both colours.
      final shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [top, bottom],
      ).createShader(row);
      canvas.drawRect(
        row,
        Paint()
          ..shader = shader
          ..isAntiAlias = false,
      );
    }
  }

  @override
  bool shouldRepaint(_SunPainter old) => old.top != top || old.bottom != bottom;
}

class _StarsPainter extends CustomPainter {
  const _StarsPainter(this.colors);

  final ArcadeColors colors;

  /// Where they stand, in hundredths of the stage.
  static const _stars = [
    (4, 6),
    (9, 30),
    (15, 12),
    (3, 52),
    (11, 64),
    (24, 3),
    (40, 2),
    (62, 3),
    (78, 4),
    (88, 14),
    (95, 34),
    (91, 58),
    (97, 8),
    (85, 68),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    for (final (index, (x, y)) in _stars.indexed) {
      final yellow = (index + 1) % 4 == 0;
      final color = yellow
          ? colors.labelAccent
          : (index + 1) % 3 == 0
          ? colors.stateLit
          : colors.textStrong;
      canvas.drawRect(
        Offset(size.width * x / 100, size.height * y / 100) & Size.square(yellow ? 2 : 3),
        Paint()..color = color.withValues(alpha: 0.7),
      );
    }
  }

  @override
  bool shouldRepaint(_StarsPainter old) => old.colors != colors;
}
