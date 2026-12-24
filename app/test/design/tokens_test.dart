import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

/// The variables of the React app's tokens. Both apps exist for a while, and must look the same.
final _css = {
  for (final match in RegExp(
    r'--([\w-]+):\s*([^;]+);',
  ).allMatches(File('../web/src/styles/tokens.css').readAsStringSync().replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')))
    match.group(1)!: match.group(2)!.trim(),
};

Color _colour(String value) {
  final hex = RegExp(r'^#([0-9a-f]{6})$').firstMatch(value);
  if (hex != null) return Color(0xFF000000 | int.parse(hex.group(1)!, radix: 16));
  final parts = RegExp(r'^rgba\((\d+), (\d+), (\d+), ([\d.]+)\)$').firstMatch(value)!;
  return Color.fromRGBO(
    int.parse(parts.group(1)!),
    int.parse(parts.group(2)!),
    int.parse(parts.group(3)!),
    double.parse(parts.group(4)!),
  );
}

double _px(String name) => double.parse(_css[name]!.replaceFirst('px', ''));
double _rem(String value) => double.parse(value.replaceFirst('rem', '')) * 16;
Duration _ms(String name) => Duration(milliseconds: int.parse(_css[name]!.replaceFirst('ms', '')));

/// `clamp(2.75rem, 1.9rem + 3.6vw, 4.5rem)` in a window of [width].
double _clamp(String name, double width) {
  final parts = RegExp(r'^clamp\(([\d.]+)rem, ([\d.]+)rem \+ ([\d.]+)vw, ([\d.]+)rem\)$').firstMatch(_css[name]!)!;
  double at(int group) => double.parse(parts.group(group)!);
  return math.max(at(1) * 16, math.min(at(2) * 16 + at(3) * width / 100, at(4) * 16));
}

void main() {
  const colors = ArcadeColors();

  test('the palette is the one of tokens.css', () {
    final css = {
      for (final MapEntry(:key, :value) in _css.entries)
        if (key.startsWith('palette-')) key.substring('palette-'.length): _colour(value),
    };
    expect(css, isNotEmpty);
    expect(colors.palette.byCssName, css);
  });

  test('each role points at the same colour of the palette', () {
    final palette = colors.palette.byCssName;
    final roles = {
      for (final MapEntry(:key, :value) in _css.entries)
        if (!key.startsWith('palette-') && value.startsWith('var(--palette-'))
          key: palette[value.substring('var(--palette-'.length, value.length - 1)],
    };
    expect(roles.length, greaterThan(30));
    expect(colors.byCssName, roles);
  });

  test('depth, radii, spacing, durations and layout have the same sizes', () {
    expect([ArcadeDepth.sm, ArcadeDepth.md, ArcadeDepth.lg], [_px('depth-sm'), _px('depth'), _px('depth-lg')]);
    expect([ArcadeRadius.sm, ArcadeRadius.md], [_px('radius-sm'), _px('radius-md')]);
    expect(
      [
        ArcadeSpace.s1,
        ArcadeSpace.s2,
        ArcadeSpace.s3,
        ArcadeSpace.s4,
        ArcadeSpace.s5,
        ArcadeSpace.s6,
        ArcadeSpace.s7,
        ArcadeSpace.s8,
      ],
      [for (var i = 1; i <= 8; i++) _px('space-$i')],
    );
    expect(
      [ArcadeMotion.press, ArcadeMotion.thumb, ArcadeMotion.undo, ArcadeMotion.leave],
      [_ms('motion-press'), _ms('motion-thumb'), _ms('motion-undo'), _ms('motion-leave')],
    );
    expect(ArcadeLayout.railWidth, _px('rail-width'));
  });

  test('the type has the same families and sizes', () {
    const type = ArcadeType(colors);
    expect(_css['font-display'], startsWith('"${ArcadeFonts.display}"'));
    expect(_css['font-body'], startsWith('"${ArcadeFonts.body}"'));
    expect(_css['font-pixel'], startsWith('"${ArcadeFonts.pixel}"'));
    expect(type.h2.fontSize, _rem(_css['fs-h2']!));
    expect(type.h3.fontSize, _rem(_css['fs-h3']!));
    expect(type.body.fontSize, _rem(_css['fs-body']!));
    expect(type.small.fontSize, _rem(_css['fs-small']!));
    expect(type.label.fontSize, _rem(_css['fs-pixel']!));
    for (final width in [320.0, 375.0, 768.0, 1280.0, 2000.0]) {
      expect(type.mega(width).fontSize, closeTo(_clamp('fs-mega', width), 0.001), reason: 'mega at $width');
      expect(type.h1(width).fontSize, closeTo(_clamp('fs-h1', width), 0.001), reason: 'h1 at $width');
    }
  });

  test('every style can draw the letters outside basic Latin', () {
    const type = ArcadeType(colors);
    for (final style in [type.mega(375), type.h1(375), type.h2, type.h3, type.label, type.logo(20)]) {
      expect(style.fontFamilyFallback, ['Atkinson Hyperlegible', 'Atkinson Hyperlegible Ext']);
    }
    for (final style in [type.body, type.bodyStrong, type.small, type.fieldLabel, type.taskTitle, type.rowName]) {
      expect(style.fontFamilyFallback, ['Atkinson Hyperlegible Ext']);
    }
  });
}
