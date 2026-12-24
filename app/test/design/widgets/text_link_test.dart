import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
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

  testWidgets('in a sentence it goes on to the next line, and only its letters are pressed', (tester) async {
    var followed = 0;
    const before = 'You can also choose ';
    late TextStyle style;
    await pumpDesign(
      tester,
      Builder(
        builder: (context) {
          style = context.type.body;
          return SizedBox(
            width: 240,
            child: ArcadeText.rich(
              TextSpan(
                children: [
                  const TextSpan(text: before),
                  TextLink.span(context, 'a new password by email', id: 'reset', url: '/', onPressed: () => followed++),
                  const TextSpan(text: '.'),
                ],
              ),
              style: style,
            ),
          );
        },
      ),
    );
    final text = tester.getRect(find.byType(ArcadeText));
    expect(text.height, closeTo(2 * 16 * style.height!, 0.5));
    final link = tester.getRect(byId('link.reset'));
    expect((link.top - text.top).abs(), lessThan(6));
    await tester.tapAt(text.topLeft + const Offset(8, 12));
    expect(followed, 0);
    await tester.tapAt(text.topLeft + const Offset(8, 36));
    expect(followed, 1);
    await tester.tap(byId('link.reset'));
    await tab(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(followed, 3);
    expect(find.bySemanticsLabel(before.trim()), findsOneWidget);
    expect(find.bySemanticsLabel('.'), findsOneWidget);
  });
}
