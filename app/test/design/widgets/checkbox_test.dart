import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';

import '../support.dart';

void main() {
  final box = find.byType(ArcadeCheckbox);

  testWidgets('its target is 44px wide and its key 32px', (tester) async {
    await pumpDesign(
      tester,
      ArcadeCheckbox(id: 'a', label: 'Done: Water the plants', checked: false, onChanged: (_) {}),
    );
    expect(tester.getSize(box), const Size(44, 44));
    expect(tester.getSize(find.byType(Face)), const Size(32, 32));
  });

  testWidgets('it asks for the other value, from the corner of its target and from Space', (tester) async {
    final asked = <bool>[];
    await pumpDesign(tester, ArcadeCheckbox(id: 'a', label: 'Done', checked: false, onChanged: asked.add));
    await tester.tapAt(tester.getTopLeft(box) + const Offset(1, 1));
    await tab(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(asked, [true, true]);
  });

  testWidgets('done stays down and glows', (tester) async {
    await pumpDesign(tester, ArcadeCheckbox(id: 'a', label: 'Done: Water', checked: true, onChanged: (_) {}));
    final look = lookOf(tester, box);
    expect(look.face, colors.stateLit);
    expect(look.shift, const Offset(3, 3));
    expect(look.shadows.single.blur, 14);
    expect(
      tester.getSemantics(byId('checkbox.a')),
      isSemantics(label: 'Done: Water', hasCheckedState: true, isChecked: true, hasTapAction: true),
    );
  });

  testWidgets('a busy one does nothing', (tester) async {
    await pumpDesign(
      tester,
      ArcadeCheckbox(id: 'a', label: 'Done', checked: false, busy: true, onChanged: (_) => fail('pressed')),
    );
    await tester.tap(box);
    await tester.pumpAndSettle();
    expect(lookOf(tester, box).edge, colors.borderLine);
  });

  testWidgets('held down, a ticked one goes dark until the release', (tester) async {
    await pumpDesign(tester, ArcadeCheckbox(id: 'a', label: 'Done', checked: true, onChanged: (_) {}));
    final press = await tester.startGesture(tester.getCenter(box));
    await tester.pump();
    expect(lookOf(tester, box).shadows, isEmpty);
    expect(lookOf(tester, box).face, colors.stateLit);
    await press.up();
    await tester.pump(const Duration(milliseconds: 200));
    expect(lookOf(tester, box).shadows.single.blur, 14);
  });
}
