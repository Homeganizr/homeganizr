import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';

import '../support.dart';

void main() {
  testWidgets('a part of a screen is a region with the words of its heading', (tester) async {
    await pumpDesign(
      tester,
      const PageSection(
        id: 'today',
        label: 'Today',
        child: Column(mainAxisSize: MainAxisSize.min, children: [Text('Bins'), Text('Plants')]),
      ),
    );
    final data = tester.getSemantics(byId('section.today')).getSemanticsData();
    expect((data.role, data.label), (SemanticsRole.region, 'Today'));
  });
}
