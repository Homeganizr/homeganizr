import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

import '../support.dart';

void main() {
  testWidgets('it has a number, a heading and its content', (tester) async {
    await pumpDesign(tester, const Panel(id: 'language', number: 3, title: 'Language', child: Text('Inside')));
    expect(find.text('03'), findsOneWidget);
    expect(find.text('Inside'), findsOneWidget);
    expect(tester.getSemantics(byId('heading.language')), isSemantics(label: 'Language', isHeader: true));
  });
}
