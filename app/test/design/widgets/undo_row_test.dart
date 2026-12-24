import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

import '../support.dart';

void main() {
  Widget card({required TaskCardStatus status}) => TaskCard(
    id: 'a',
    title: 'Water',
    checkLabel: 'Done: Water',
    status: status,
    undo: UndoRow(id: 'a', text: 'Done', leaves: 'Leaves the list', undoLabel: 'Undo', onUndo: () {}),
  );
  double share(WidgetTester tester) =>
      tester.widget<FractionallySizedBox>(find.byType(FractionallySizedBox)).widthFactor!;

  testWidgets('the bar runs down in 6 seconds', (tester) async {
    await pumpDesign(tester, card(status: TaskCardStatus.donePending));
    expect(share(tester), 1);
    await tester.pump(const Duration(seconds: 3));
    expect(share(tester), closeTo(0.5, 0.01));
    await tester.pump(const Duration(seconds: 3));
    expect(share(tester), closeTo(0, 0.01));
  });

  testWidgets('with reduced motion there is no bar, and the key is there', (tester) async {
    await pumpDesign(tester, card(status: TaskCardStatus.donePending), reducedMotion: true);
    expect(find.byType(FractionallySizedBox), findsNothing);
    expect(byId('button.undo.a'), findsOneWidget);
  });
}
