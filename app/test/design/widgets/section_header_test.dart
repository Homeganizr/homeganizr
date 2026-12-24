import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

import '../support.dart';

void main() {
  setUpAll(loadFonts);

  testWidgets('the note stays on one line beside the heading', (tester) async {
    await pumpDesign(
      tester,
      const SizedBox(
        width: 307,
        child: SectionHeader('Still open', note: 'From earlier days', id: 'open'),
      ),
    );
    expect(tester.getSize(find.byType(SmallLabel)).height, lessThan(17));
    expect(tester.getTopRight(find.byType(SmallLabel)).dx, tester.getTopRight(find.byType(SectionHeader)).dx);
    expect(tester.getSemantics(byId('heading.open')), isSemantics(isHeader: true, label: 'Still open'));
  });

  testWidgets('both wrap when the text is large', (tester) async {
    await pumpDesign(
      tester,
      const SizedBox(width: 307, child: SectionHeader('Still open', note: 'From earlier days')),
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
  });
}
