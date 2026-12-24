import 'package:material_ui/material_ui.dart';

/// The design tokens, in two levels, as in `web/src/styles/tokens.css`:
///
/// 1. [ArcadePalette]: raw colours. A colour variant is a new palette and nothing else.
/// 2. [ArcadeColors]: roles that point at the palette. Widgets use these only.
///
/// This is the only file that may hold a raw colour value; `test/design/raw_colours_test.dart` enforces it. A second
/// test compares every value with `tokens.css`, so that the two apps cannot drift while both exist.
@immutable
class ArcadePalette {
  const ArcadePalette({
    this.ink950 = const Color(0xFF07061A),
    this.ink900 = const Color(0xFF0D0B26),
    this.ink800 = const Color(0xFF15123A),
    this.ink700 = const Color(0xFF1F1B52),
    this.ink600 = const Color(0xFF2E2873),
    this.ink500 = const Color(0xFF463FA0),
    this.lilac50 = const Color(0xFFF4F1FF),
    this.lilac200 = const Color(0xFFB8B2E8),
    this.lilac300 = const Color(0xFF8D87C7),
    this.lilac400 = const Color(0xFF6A659C),
    this.magenta = const Color(0xFFFF2E9A),
    this.magentaDeep = const Color(0xFFA1105E),
    this.cyan = const Color(0xFF22E5FF),
    this.cyanDeep = const Color(0xFF0C7F99),
    this.cyanSoft = const Color(0xFFA5F4FF),
    this.yellow = const Color(0xFFFFE345),
    this.yellowDeep = const Color(0xFFA38C00),
    this.lime = const Color(0xFFB6FF3B),
    this.violet = const Color(0xFFB99BFF),
    this.sky = const Color(0xFF8FB4FF),
    this.paper = const Color(0xFFFFFFFF),
    this.printInk = const Color(0xFF000000),
    this.whiteA08 = const Color.fromRGBO(255, 255, 255, 0.08),
    this.whiteA10 = const Color.fromRGBO(255, 255, 255, 0.1),
    this.whiteA45 = const Color.fromRGBO(255, 255, 255, 0.45),
    this.blackA55 = const Color.fromRGBO(0, 0, 0, 0.55),
    this.ink500A13 = const Color.fromRGBO(70, 63, 160, 0.13),
    this.ink950A82 = const Color.fromRGBO(7, 6, 26, 0.82),
    this.cyanA45 = const Color.fromRGBO(34, 229, 255, 0.45),
    this.magentaA50 = const Color.fromRGBO(255, 46, 154, 0.5),
  });

  final Color ink950, ink900, ink800, ink700, ink600, ink500;
  final Color lilac50, lilac200, lilac300, lilac400;
  final Color magenta, magentaDeep, cyan, cyanDeep, cyanSoft, yellow, yellowDeep, lime, violet, sky;
  final Color paper, printInk;
  final Color whiteA08, whiteA10, whiteA45, blackA55, ink500A13, ink950A82, cyanA45, magentaA50;

  /// The palette by the names of `tokens.css`, without `--palette-`.
  Map<String, Color> get byCssName => {
    'ink-950': ink950,
    'ink-900': ink900,
    'ink-800': ink800,
    'ink-700': ink700,
    'ink-600': ink600,
    'ink-500': ink500,
    'lilac-50': lilac50,
    'lilac-200': lilac200,
    'lilac-300': lilac300,
    'lilac-400': lilac400,
    'magenta': magenta,
    'magenta-deep': magentaDeep,
    'cyan': cyan,
    'cyan-deep': cyanDeep,
    'cyan-soft': cyanSoft,
    'yellow': yellow,
    'yellow-deep': yellowDeep,
    'lime': lime,
    'violet': violet,
    'sky': sky,
    'paper': paper,
    'print-ink': printInk,
    'white-a08': whiteA08,
    'white-a10': whiteA10,
    'white-a45': whiteA45,
    'black-a55': blackA55,
    'ink-500-a13': ink500A13,
    'ink-950-a82': ink950A82,
    'cyan-a45': cyanA45,
    'magenta-a50': magentaA50,
  };
}

/// What a colour is for. Read it with `context.colors`.
@immutable
class ArcadeColors extends ThemeExtension<ArcadeColors> {
  const ArcadeColors([this.palette = const ArcadePalette()]);

  final ArcadePalette palette;

  // Surface
  Color get surfacePage => palette.ink900;
  Color get surfaceCard => palette.ink800;
  Color get surfaceWell => palette.ink950;
  Color get surfaceKey => palette.ink700;
  Color get surfaceKeyOff => palette.ink800;
  Color get surfaceBackdrop => palette.ink950A82;
  Color get surfaceGridLine => palette.ink500A13;

  // A printed label: dark on white whatever the theme, so that a phone can scan it
  Color get surfaceLabel => palette.paper;
  Color get textOnLabel => palette.printInk;

  // Borders
  Color get borderLine => palette.ink600;
  Color get borderKey => palette.ink500;

  // Text
  Color get textStrong => palette.lilac50;
  Color get textDim => palette.lilac200;
  Color get textFaint => palette.lilac300;
  Color get textOff => palette.lilac400;
  Color get textOnLit => palette.ink950;

  // Action (the one main thing to press)
  Color get actionFace => palette.magenta;
  Color get actionSlab => palette.magentaDeep;
  Color get actionGlow => palette.magentaA50;
  Color get actionLabel => palette.ink950;

  /// A role (the owner), as opposed to a state (cyan): the outline of a tag.
  Color get tagRole => palette.magenta;

  // State (selected, done, current; rooms)
  Color get stateLit => palette.cyan;
  Color get stateSlab => palette.cyanDeep;
  Color get stateSoft => palette.cyanSoft;
  Color get stateGlow => palette.cyanA45;

  // Small labels and the focus ring: the yellow third accent
  Color get labelAccent => palette.yellow;
  Color get labelAccentSlab => palette.yellowDeep;
  Color get focusRing => palette.yellow;

  // Key bevels and sunk wells
  Color get keyBevel => palette.whiteA08;
  Color get keyBevelStrong => palette.whiteA10;
  Color get keyBevelAction => palette.whiteA45;
  Color get keySlab => palette.ink600;
  Color get wellShadow => palette.blackA55;

  // Member markers: people only. Cyan stays reserved for state.
  Color get memberMagenta => palette.magenta;
  Color get memberYellow => palette.yellow;
  Color get memberLime => palette.lime;
  Color get memberViolet => palette.violet;
  Color get memberSky => palette.sky;

  /// Only the alpha of a mask counts: what stays and what fades out (the edge of a row that scrolls).
  Color get maskKeep => palette.printInk;
  Color get maskFade => none;

  /// No colour at all (CSS `transparent`).
  Color get none => const Color(0x00000000);

  /// Behind a text that is selected: Chromium's own colour on a dark page. tokens.css sets none.
  Color get textSelection => const Color(0xCC3E628A);

  /// The roles by the names of `tokens.css`, without `--`.
  Map<String, Color> get byCssName => {
    'surface-page': surfacePage,
    'surface-card': surfaceCard,
    'surface-well': surfaceWell,
    'surface-key': surfaceKey,
    'surface-key-off': surfaceKeyOff,
    'surface-backdrop': surfaceBackdrop,
    'surface-grid-line': surfaceGridLine,
    'surface-label': surfaceLabel,
    'text-on-label': textOnLabel,
    'border-line': borderLine,
    'border-key': borderKey,
    'text-strong': textStrong,
    'text-dim': textDim,
    'text-faint': textFaint,
    'text-off': textOff,
    'text-on-lit': textOnLit,
    'action-face': actionFace,
    'action-slab': actionSlab,
    'action-glow': actionGlow,
    'action-label': actionLabel,
    'tag-role': tagRole,
    'state-lit': stateLit,
    'state-slab': stateSlab,
    'state-soft': stateSoft,
    'state-glow': stateGlow,
    'label-accent': labelAccent,
    'label-accent-slab': labelAccentSlab,
    'focus-ring': focusRing,
    'key-bevel': keyBevel,
    'key-bevel-strong': keyBevelStrong,
    'key-bevel-action': keyBevelAction,
    'key-slab': keySlab,
    'well-shadow': wellShadow,
    'member-magenta': memberMagenta,
    'member-yellow': memberYellow,
    'member-lime': memberLime,
    'member-violet': memberViolet,
    'member-sky': memberSky,
  };

  @override
  ArcadeColors copyWith({ArcadePalette? palette}) => ArcadeColors(palette ?? this.palette);

  /// A variant replaces the other at once: nothing in the design blends two palettes.
  @override
  ArcadeColors lerp(ArcadeColors? other, double t) => other == null || t < 0.5 ? this : other;
}

/// Depth: hard offset slabs, zero blur.
abstract final class ArcadeDepth {
  static const double sm = 3;
  static const double md = 4;
  static const double lg = 8;
}

/// Radii: squared, barely eased.
abstract final class ArcadeRadius {
  static const double sm = 2;
  static const double md = 4;
}

/// Spacing (4px base).
abstract final class ArcadeSpace {
  static const double s1 = 4;
  static const double s2 = 8;
  static const double s3 = 12;
  static const double s4 = 16;
  static const double s5 = 24;
  static const double s6 = 32;
  static const double s7 = 48;
  static const double s8 = 64;
}

abstract final class ArcadeMotion {
  static const press = Duration(milliseconds: 70);
  static const thumb = Duration(milliseconds: 110);
  static const undo = Duration(milliseconds: 6000);
  static const leave = Duration(milliseconds: 260);
}

/// Widths of the window from which a layout changes.
abstract final class ArcadeBreakpoints {
  /// Below this, the narrowest phones: the bottom bar's labels are smaller.
  static const double narrow = 375;

  /// From this width a form has two columns and a page has wider margins.
  static const double wide = 640;

  /// From this width the menu is a rail on the left.
  static const double computer = 1000;
}

abstract final class ArcadeLayout {
  static const double railWidth = 248;
}

/// The families. A text without the fallbacks shows a letter that its font lacks as an empty box on web.
abstract final class ArcadeFonts {
  static const display = 'Bungee';
  static const pixel = 'Silkscreen';
  static const body = 'Atkinson Hyperlegible';
  static const _bodyExt = 'Atkinson Hyperlegible Ext';

  static const fallback = [body, _bodyExt];
  static const bodyFallback = [_bodyExt];
}

/// The type styles. Read them with `context.type`; change only the colour, with `copyWith`.
@immutable
class ArcadeType {
  const ArcadeType(this.colors);

  final ArcadeColors colors;

  static const double fsH2 = 20;
  static const double fsH3 = 16;
  static const double fsBody = 16;
  static const double fsSmall = 14;
  static const double fsPixel = 12;

  /// `--fs-mega`: grows with the window, from 44 to 72.
  static double fsMega(double windowWidth) => (30.4 + 0.036 * windowWidth).clamp(44, 72);

  /// `--fs-h1`: grows with the window, from 28 to 40.
  static double fsH1(double windowWidth) => (22.4 + 0.014 * windowWidth).clamp(28, 40);

  /// Any style of the design. [spacing] is in em, as in the CSS.
  TextStyle _style(
    String family,
    double size,
    double height, {
    FontWeight weight = FontWeight.w400,
    double spacing = 0,
    Color? color,
    List<Shadow>? shadows,
    bool tabular = false,
  }) => TextStyle(
    inherit: false,
    fontFamily: family,
    fontFamilyFallback: family == ArcadeFonts.body ? ArcadeFonts.bodyFallback : ArcadeFonts.fallback,
    fontSize: size,
    height: height,
    leadingDistribution: TextLeadingDistribution.even,
    fontWeight: weight,
    letterSpacing: spacing * size,
    color: color ?? colors.textStrong,
    shadows: shadows,
    fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
    textBaseline: TextBaseline.alphabetic,
    decoration: TextDecoration.none,
  );

  /// Bungee, for headings and the labels of keys.
  TextStyle display(double size, {double height = 1, double spacing = 0, Color? color, List<Shadow>? shadows}) =>
      _style(ArcadeFonts.display, size, height, spacing: spacing, color: color, shadows: shadows);

  /// Silkscreen, for small cabinet labels.
  TextStyle pixel(
    double size, {
    double height = 1.3,
    double spacing = 0.06,
    Color? color,
    bool bold = false,
    bool tabular = false,
  }) => _style(
    ArcadeFonts.pixel,
    size,
    height,
    spacing: spacing,
    color: color ?? colors.textDim,
    weight: bold ? FontWeight.w700 : FontWeight.w400,
    tabular: tabular,
  );

  /// Atkinson Hyperlegible, for everything that is read.
  TextStyle text(double size, {double height = 1.5, Color? color, bool bold = false, bool tabular = false}) => _style(
    ArcadeFonts.body,
    size,
    height,
    color: color,
    weight: bold ? FontWeight.w700 : FontWeight.w400,
    tabular: tabular,
  );

  /// The title of a main screen, on its two hard slabs.
  TextStyle mega(double windowWidth) => display(
    fsMega(windowWidth),
    height: 0.95,
    spacing: 0.01,
    // The first is the lowest, the other way round from CSS.
    shadows: [
      Shadow(offset: const Offset(6, 6), color: colors.stateSlab),
      Shadow(offset: const Offset(3, 3), color: colors.actionFace),
    ],
  );
  TextStyle h1(double windowWidth) => display(fsH1(windowWidth), height: 1.05);
  TextStyle get h2 => display(fsH2, height: 1.15);
  TextStyle get h3 => display(fsH3, height: 1.2);

  /// The small cabinet label. The widget [SmallLabel] writes it in capitals.
  TextStyle get label => pixel(fsPixel);

  TextStyle get body => text(fsBody);
  TextStyle get bodyDim => text(fsBody, color: colors.textDim);
  TextStyle get bodyStrong => text(fsBody, bold: true);
  TextStyle get small => text(fsSmall, color: colors.textDim);
  TextStyle get fieldLabel => text(15, bold: true);

  /// The title of a task, and the name in a row.
  TextStyle get taskTitle => text(17, height: 1.3, bold: true);
  TextStyle get rowName => text(17, bold: true);

  /// The wordmark, [size] tall.
  TextStyle logo(double size) => display(
    size,
    spacing: 0.02,
    shadows: [Shadow(offset: const Offset(2, 2), color: colors.actionFace)],
  );
  TextStyle logoLit(double size) => display(
    size,
    spacing: 0.02,
    color: colors.stateLit,
    shadows: [Shadow(offset: const Offset(2, 2), color: colors.stateSlab)],
  );
}
