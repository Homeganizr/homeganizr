import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// The app's theme. Material gives behaviour only (routes, text editing); its colours, ripples, paddings and elevation
/// do not show anywhere.
ThemeData arcadeTheme([ArcadeColors colors = const ArcadeColors()]) {
  final type = ArcadeType(colors);
  return ThemeData(
    brightness: Brightness.dark,
    useMaterial3: true,
    colorScheme: ColorScheme.dark(
      primary: colors.stateLit,
      onPrimary: colors.textOnLit,
      secondary: colors.actionFace,
      onSecondary: colors.actionLabel,
      error: colors.actionFace,
      onError: colors.actionLabel,
      surface: colors.surfacePage,
      onSurface: colors.textStrong,
    ),
    scaffoldBackgroundColor: colors.surfacePage,
    canvasColor: colors.surfacePage,
    fontFamily: ArcadeFonts.body,
    fontFamilyFallback: ArcadeFonts.bodyFallback,
    textTheme: TextTheme(bodyLarge: type.body, bodyMedium: type.body, bodySmall: type.small),
    splashFactory: NoSplash.splashFactory,
    splashColor: colors.none,
    highlightColor: colors.none,
    hoverColor: colors.none,
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: colors.textStrong,
      selectionColor: colors.textSelection,
      selectionHandleColor: colors.stateLit,
    ),
    extensions: [colors],
  );
}

extension ArcadeContext on BuildContext {
  /// The colour roles.
  ArcadeColors get colors => Theme.of(this).extension<ArcadeColors>() ?? const ArcadeColors();

  /// The type styles.
  ArcadeType get type => ArcadeType(colors);

  /// The width of the window. Layouts change at the widths of [ArcadeBreakpoints].
  double get windowWidth => MediaQuery.sizeOf(this).width;

  bool get isWide => windowWidth >= ArcadeBreakpoints.wide;
  bool get isComputer => windowWidth >= ArcadeBreakpoints.computer;

  /// The person asked their system for less motion: a movement is instant, a running bar is not shown.
  bool get reducedMotion => MediaQuery.disableAnimationsOf(this) || MediaQuery.reduceMotionOf(this);
}
