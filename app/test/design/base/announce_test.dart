import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';

void main() {
  testWidgets('a sentence is said each time that it is asked for, politely or as an alert', (tester) async {
    announce('Kitchen added.');
    announce('Kitchen added.');
    announce('No answer.', alert: true);
    final said = tester.takeAnnouncements();
    expect(said.map((one) => one.message), ['Kitchen added.', 'Kitchen added.', 'No answer.']);
    expect(said.map((one) => one.assertiveness), [Assertiveness.polite, Assertiveness.polite, Assertiveness.assertive]);
  });
}
