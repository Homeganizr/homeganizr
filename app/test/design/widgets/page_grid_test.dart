import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

import '../support.dart';

void main() {
  testWidgets('the text of the page can be selected, and is no stop for Tab', (tester) async {
    await pumpDesign(tester, ArcadeButton(id: 'a', label: 'Save', onPressed: () {}));
    expect(find.byType(SelectionArea), findsOneWidget);
    await tab(tester);
    expect(hasRing(tester, byId('button.a')), isTrue);
  });
}
