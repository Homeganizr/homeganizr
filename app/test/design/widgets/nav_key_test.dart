import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

import '../support.dart';

void main() {
  setUpAll(loadFonts);

  NavKey key({bool current = false, NavKeyLook look = NavKeyLook.bar}) => NavKey(
    id: 'now',
    icon: ArcadeIcons.now,
    label: 'Now',
    url: '/now',
    current: current,
    look: look,
    onPressed: () {},
  );

  testWidgets('the key of the open screen is held down and lit', (tester) async {
    await pumpDesign(tester, SizedBox(width: 80, child: key(current: true)));
    expect(lookOf(tester, find.byType(NavKey)).shift, const Offset(4, 4));
    expect(lookOf(tester, find.byType(NavKey)).edge, colors.stateLit);
    expect(tester.getSemantics(byId('link.nav.now')), isSemantics(label: 'Now', isLink: true, isSelected: true));
    await pumpDesign(tester, SizedBox(width: 80, child: key()));
    expect(lookOf(tester, find.byType(NavKey)).shift, Offset.zero);
  });

  testWidgets('it is 58px high in the bar and 46px in the rail, and keeps its label with large text', (tester) async {
    await pumpDesign(tester, SizedBox(width: 80, child: key()));
    expect(tester.getSize(find.byType(NavKey)).height, 58);
    await pumpDesign(tester, SizedBox(width: 200, child: key(look: NavKeyLook.rail)));
    expect(tester.getSize(find.byType(NavKey)).height, 46);
    await pumpDesign(tester, SizedBox(width: 60, child: key()), textScale: 2);
    expect(tester.takeException(), isNull);
  });
}
