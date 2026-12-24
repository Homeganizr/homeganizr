import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';

import '../support.dart';

void main() {
  testWidgets('it shows the time and says it in words', (tester) async {
    await pumpDesign(tester, const TimePlate('8:30 AM', semanticLabel: 'At 8:30 AM'));
    expect(find.text('8:30 AM'), findsOneWidget);
    expect(find.bySemanticsLabel('At 8:30 AM'), findsOneWidget);
    expect(lookOf(tester, find.byType(TimePlate)).face, colors.surfaceWell);
  });
}
