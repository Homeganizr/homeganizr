import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/fallback_fonts.dart';

void main() {
  test('the fallback fonts that this version of Flutter asks for are in the app', () {
    final fonts = fallbackFonts(Platform.environment['FLUTTER_ROOT']!);
    expect(fonts, hasLength(greaterThan(10)));
    for (final font in fonts) {
      expect(File('$folder/$font').existsSync(), isTrue, reason: '$font: run `dart run tool/fallback_fonts.dart`');
    }
  });

  test('the engine is told to use them', () {
    expect(File('web/flutter_bootstrap.js').readAsStringSync(), contains('fontFallbackBaseUrl: "fallback_fonts/"'));
  });
}
