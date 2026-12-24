import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';

import '../support.dart';

void main() {
  setUpAll(loadFonts);

  testWidgets('it is a link with an address, and a press and Enter follow it', (tester) async {
    var followed = 0;
    await pumpDesign(tester, TextLink('Sign in', id: 'signin', url: '/signin', onPressed: () => followed++));
    final link = byId('link.signin');
    expect(tester.getSemantics(link), isSemantics(label: 'Sign in', isLink: true));
    expect(tester.getSemantics(link).linkUrl, Uri.parse('/signin'));
    await tester.tap(link);
    await tab(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(followed, 2);
  });
}
