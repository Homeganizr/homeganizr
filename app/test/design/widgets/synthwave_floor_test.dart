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
}
