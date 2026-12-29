import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';

import '../support.dart';

void main() {
  setUpAll(loadFonts);

  Widget key({bool current = false, String name = 'Sam', VoidCallback? onPressed}) => Center(
    child: MemberKey(
      name,
      id: 'me',
      color: MemberColor.lime,
      label: 'Me, $name',
      url: '/me',
      current: current,
      onPressed: onPressed ?? () {},
    ),
  );

  testWidgets('it is a link with a spoken name, 44px square also with large text', (tester) async {
    var pressed = 0;
    for (final textScale in [1.0, 2.0]) {
      await pumpDesign(tester, key(onPressed: () => pressed++), textScale: textScale);
      expect(tester.getSize(byId('link.me')), const Size.square(44));
      expect(tester.takeException(), isNull);
    }
    expect(tester.getSemantics(byId('link.me')), isSemantics(label: 'Me, Sam', isLink: true));
    expect(find.text('S'), findsOneWidget);
    await tester.tap(byId('link.me'));
    await tab(tester);
    expect(hasRing(tester, byId('link.me')), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(pressed, 2);
  });

  testWidgets('on its screen it is held down, lit and selected', (tester) async {
    await pumpDesign(tester, key(current: true));
    expect(lookOf(tester, byId('link.me')).shift, const Offset(3, 3));
    expect(lookOf(tester, byId('link.me')).edge, colors.stateLit);
    expect(tester.getSemantics(byId('link.me')), isSemantics(isSelected: true));
    await pumpDesign(tester, key());
    expect(lookOf(tester, byId('link.me')).shift, Offset.zero);
  });
}
