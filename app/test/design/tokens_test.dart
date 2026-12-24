import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';

void main() {
  const colors = ArcadeColors();

  test('each role points at a colour of the palette, so that a new palette changes them all', () {
    final palette = colors.palette.byName.values.toSet();
    expect(colors.byName.entries.where((role) => !palette.contains(role.value)), isEmpty);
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
