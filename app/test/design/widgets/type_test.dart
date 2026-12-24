import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

import '../support.dart';

void main() {
  setUpAll(loadFonts);

  testWidgets('a heading has the level of its look, or the one that is given', (tester) async {
    await pumpDesign(
      tester,
      const Column(
        children: [
          Heading('Now', look: HeadingLook.mega, id: 'page'),
          Heading('Still open', look: HeadingLook.h2, level: 3, id: 'open'),
          Heading('Only looks like one', look: HeadingLook.h3, level: 0),
        ],
      ),
    );
    expect(tester.getSemantics(byId('heading.page')).headingLevel, 1);
    expect(tester.getSemantics(byId('heading.open')).headingLevel, 3);
    expect(tester.getSemantics(find.text('Only looks like one')), isSemantics(isHeader: false));
  });

  testWidgets('a small label is drawn in capitals and read as it is written', (tester) async {
    await pumpDesign(tester, const SmallLabel('From earlier days'));
    expect(find.text('FROM EARLIER DAYS'), findsOneWidget);
    expect(find.bySemanticsLabel('From earlier days'), findsOneWidget);
  });

  testWidgets('a text takes exactly the height of its lines', (tester) async {
    const type = ArcadeType(colors);
    await pumpDesign(tester, ArcadeText('Small', style: type.small));
    expect(tester.getSize(find.byType(ArcadeText)).height, 21);
    await pumpDesign(tester, SizedBox(width: 90, child: ArcadeText('Wipe the fridge shelves', style: type.small)));
    expect(tester.getSize(find.byType(ArcadeText)).height, 42);
  });

  testWidgets('the wordmark is read as one word', (tester) async {
    await pumpDesign(tester, const Logo());
    expect(find.bySemanticsLabel('Homeganizr'), findsOneWidget);
  });
}
