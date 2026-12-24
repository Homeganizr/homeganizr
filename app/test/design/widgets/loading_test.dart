import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';

import '../support.dart';

void main() {
  testWidgets('it says what is read, and nothing moves', (tester) async {
    await pumpDesign(tester, const LoadingLine('Reading your tasks…', id: 'tasks'));
    expect(tester.getSemantics(byId('loading.tasks')).role, SemanticsRole.status);
    expect(tester.hasRunningAnimations, isFalse);
  });
}
