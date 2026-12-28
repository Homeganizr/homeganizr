import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

import '../support.dart';

void main() {
  testWidgets('a person has a coloured block with an initial', (tester) async {
    await pumpDesign(tester, const ArcadeChip.person('élodie', color: MemberColor.lime));
    expect(find.text('É'), findsOneWidget);
    expect(find.text('élodie'), findsOneWidget);
    expect(tester.widget<Container>(find.byType(Container).last).color, colors.memberLime);
    expect(tester.getSize(find.byType(ArcadeChip)).height, 26);
  });

  testWidgets('a place has a cyan outline, and nobody a dashed one', (tester) async {
    await pumpDesign(tester, const ArcadeChip.place('Garage'));
    expect(lookOf(tester, find.byType(ArcadeChip)).edge, colors.stateSlab);
    await pumpDesign(tester, const ArcadeChip.none('Nobody'));
    expect(lookOf(tester, find.byType(ArcadeChip)).dashed, isTrue);
  });

  test('no member colour is cyan, which means state', () {
    expect([for (final color in MemberColor.values) color.of(colors)], isNot(contains(colors.stateLit)));
  });

  testWidgets('the one for more places shows how many, and a screen reader says their names', (tester) async {
    await pumpDesign(tester, ArcadeChip.more(2, names: 'Hall, Attic'));
    expect(find.text('+2'), findsOneWidget);
    expect(find.bySemanticsLabel('Hall, Attic'), findsOneWidget);
    expect(find.bySemanticsLabel('+2'), findsNothing);
  });

  testWidgets('a count is quiet, and a screen reader says it in words', (tester) async {
    await pumpDesign(tester, const ArcadeChip.count('2/5', said: 'Steps ticked: 2 of 5'));
    expect(find.text('2/5'), findsOneWidget);
    expect(lookOf(tester, find.byType(ArcadeChip)).edge, colors.borderLine);
    expect(find.bySemanticsLabel('Steps ticked: 2 of 5'), findsOneWidget);
    expect(find.bySemanticsLabel('2/5'), findsNothing);
  });
}
