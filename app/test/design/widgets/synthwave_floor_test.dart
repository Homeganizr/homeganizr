import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

import '../support.dart';

void main() {
  testWidgets('it fills its width at its height and says nothing', (tester) async {
    await pumpDesign(tester, SizedBox(width: 246, child: SynthwaveFloor(fade: colors.surfaceCard)));
    expect(tester.getSize(find.byType(SynthwaveFloor)), const Size(246, 130));
    expect(tester.takeException(), isNull);
  });

  testWidgets('its lines are bright to the horizon at sign-in on a computer only', (tester) async {
    for (final (height, bright) in [(130.0, false), (180.0, true)]) {
      await pumpDesign(
        tester,
        SizedBox(
          width: 246,
          child: SynthwaveFloor(height: height, fade: colors.surfaceCard),
        ),
      );
      final fade = paints..rect();
      final lines = paints..path();
      final floor = find.descendant(of: find.byType(SynthwaveFloor), matching: find.byType(CustomPaint));
      expect(floor, bright ? (fade..path()) : (lines..rect()));
    }
  });
}
