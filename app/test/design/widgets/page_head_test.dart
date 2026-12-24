import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

import '../support.dart';

void main() {
  Widget head() => PageHead(
    'Now',
    eyebrow: 'Wednesday',
    sub: 'What today asks for.',
    action: ArcadeButton(id: 'add', label: 'Add task', onPressed: () {}),
  );

  testWidgets('its key shows on a computer only', (tester) async {
    await pumpDesign(tester, head(), size: const Size(375, 700));
    expect(byId('button.add'), findsNothing);
    await pumpDesign(tester, head(), size: const Size(1280, 800));
    expect(byId('button.add'), findsOneWidget);
  });

  testWidgets('its title is the heading of the page', (tester) async {
    await pumpDesign(tester, head());
    expect(tester.getSemantics(byId('heading.page')), isSemantics(isHeader: true, label: 'Now'));
  });
}
