import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';

import '../support.dart';

void main() {
  final toggle = find.byType(ArcadeToggle);

  FaceLook thumb(WidgetTester tester) => tester.widgetList<Face>(find.byType(Face)).last.look;

  testWidgets('the thumb slides 29px and the track lights', (tester) async {
    await pumpDesign(tester, ArcadeToggle(id: 'a', label: 'Ends on a date', value: false, onChanged: (_) {}));
    expect(thumb(tester).shift, Offset.zero);
    expect(lookOf(tester, toggle).edge, colors.borderKey);
    await pumpDesign(tester, ArcadeToggle(id: 'a', label: 'Ends on a date', value: true, onChanged: (_) {}));
    expect(thumb(tester).shift, const Offset(29, 0));
    expect(lookOf(tester, toggle).edge, colors.actionFace);
  });

  testWidgets('its words press it too, and it says its state', (tester) async {
    final asked = <bool>[];
    await pumpDesign(tester, ArcadeToggle(id: 'a', label: 'Ends on a date', value: false, onChanged: asked.add));
    await tester.tap(find.text('Ends on a date'));
    await tester.pumpAndSettle();
    expect(asked, [true]);
    expect(tester.getSize(toggle).height, 44);
    expect(
      tester.getSemantics(byId('toggle.a')),
      isSemantics(label: 'Ends on a date', hasToggledState: true, isToggled: false),
    );
  });

  testWidgets('a busy one stays lit and does nothing', (tester) async {
    await pumpDesign(
      tester,
      ArcadeToggle(id: 'a', label: 'Access', value: true, busy: true, onChanged: (_) => fail('pressed')),
    );
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(lookOf(tester, toggle).edge, colors.actionFace);
  });

  testWidgets('one without effect keeps its state and presses, but its frame does not light', (tester) async {
    final asked = <bool>[];
    await pumpDesign(
      tester,
      ArcadeToggle(id: 'a', label: 'Read Now', value: true, dimmed: true, hint: 'Off', onChanged: asked.add),
    );
    expect(thumb(tester).shift, const Offset(29, 0));
    expect(lookOf(tester, toggle).edge, colors.borderLine);
    // On and off can still be told apart.
    expect(thumb(tester).face, colors.actionFace);
    expect(thumb(tester).shadows, isNotEmpty);
    expect(tester.getSemantics(byId('toggle.a')), isSemantics(isToggled: true, isEnabled: true, hint: 'Off'));
    await tester.tap(toggle);
    expect(asked, [false]);
  });
}
