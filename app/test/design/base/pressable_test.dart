import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

import '../support.dart';

void main() {
  const down = Offset(ArcadeDepth.md, ArcadeDepth.md);
  final button = find.byType(ArcadeButton);
  late int presses;

  Widget save({bool busy = false, bool enabled = true, FocusNode? focusNode}) => ArcadeButton(
    id: 'save',
    label: 'Save',
    variant: ButtonVariant.primary,
    busy: busy,
    focusNode: focusNode,
    onPressed: enabled ? () => presses++ : null,
  );
  bool isDown(WidgetTester tester) => lookOf(tester, button).shift == down;

  setUp(() => presses = 0);

  for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
    testWidgets('a ${kind.name} press shows on pointer down and counts on release', (tester) async {
      await pumpDesign(tester, save());
      final gesture = await tester.startGesture(tester.getCenter(button), kind: kind);
      await tester.pump();
      expect(isDown(tester), isTrue);
      expect(lookOf(tester, button).shadows.last.offset, Offset.zero);
      expect(presses, 0);
      await tester.pump(const Duration(milliseconds: 200));
      await gesture.up();
      await tester.pump();
      expect(isDown(tester), isFalse);
      expect(presses, 1);
    });

    testWidgets('a ${kind.name} press comes up when the pointer leaves, and goes down when it is back', (tester) async {
      await pumpDesign(tester, save());
      final centre = tester.getCenter(button);
      final gesture = await tester.startGesture(centre, kind: kind);
      await tester.pump();
      // A finger that rests first does not start a scroll.
      await tester.pump(const Duration(milliseconds: 450));
      await gesture.moveTo(centre + const Offset(0, 90));
      await tester.pump();
      expect(isDown(tester), isFalse);
      await gesture.moveTo(centre);
      await tester.pump();
      expect(isDown(tester), isTrue);
      await gesture.moveTo(centre + const Offset(0, 90));
      await gesture.up();
      await tester.pump();
      expect(presses, 0);
    });
  }

  testWidgets('the face travels 4px in 70 ms, and its slab gets shorter by as much', (tester) async {
    await pumpDesign(tester, save());
    final gesture = await tester.startGesture(tester.getCenter(button));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 35));
    final half = paintedShift(tester, button);
    expect(half.dx, closeTo(4 * Curves.easeOut.transform(0.5), 0.01));
    expect(half.dy, half.dx);
    await tester.pump(const Duration(milliseconds: 35));
    expect(paintedShift(tester, button), down);
    expect(paintedShadows(tester, button).last.offset, Offset.zero);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(paintedShift(tester, button), Offset.zero);
    expect(paintedShadows(tester, button).last.offset, down);
  });

  testWidgets('with reduced motion the movement is there at once', (tester) async {
    await pumpDesign(tester, save(), reducedMotion: true);
    final gesture = await tester.startGesture(tester.getCenter(button));
    await tester.pump();
    expect(paintedShift(tester, button), down);
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 200));
    expect(paintedShift(tester, button), Offset.zero);
  });

  testWidgets('a quick tap of a finger can be seen', (tester) async {
    await pumpDesign(tester, save());
    await tester.tap(button);
    await tester.pump();
    expect(presses, 1);
    expect(isDown(tester), isTrue);
    await tester.pump(const Duration(milliseconds: 150));
    expect(isDown(tester), isFalse);
  });

  testWidgets('a scroll takes the press away', (tester) async {
    await pumpDesign(tester, Column(children: [save(), const SizedBox(height: 2000)]), scrolls: true);
    final gesture = await tester.startGesture(tester.getCenter(button));
    await tester.pump();
    expect(isDown(tester), isTrue);
    await gesture.moveBy(const Offset(0, -30));
    await tester.pump();
    await gesture.moveBy(const Offset(0, -30));
    await tester.pump();
    expect(isDown(tester), isFalse);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(presses, 0);
  });

  testWidgets('a mouse button held for long keeps the focus on the control', (tester) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    await pumpDesign(tester, save(focusNode: node));
    final gesture = await tester.startGesture(tester.getCenter(button), kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 300));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(node.hasPrimaryFocus, isTrue);
    expect(presses, 1);
  });

  testWidgets('Space shows the press and counts on release; Enter counts at once', (tester) async {
    await pumpDesign(tester, save());
    await tab(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(isDown(tester), isTrue);
    expect(presses, 0);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(isDown(tester), isFalse);
    expect(presses, 1);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(isDown(tester), isTrue);
    expect(presses, 2);
    // A key that is held repeats, and stays one press.
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(isDown(tester), isFalse);
    expect(presses, 2);
  });

  testWidgets('the ring shows for the keyboard only', (tester) async {
    await pumpDesign(tester, save());
    expect(hasRing(tester, button), isFalse);
    await tab(tester);
    expect(hasRing(tester, button), isTrue);
    await tester.tap(button, kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(hasRing(tester, button), isFalse);
  });

  testWidgets('the mouse lifts a control by 1px', (tester) async {
    await pumpDesign(tester, save());
    final mouse = await mouseAt(tester, Offset.zero);
    await mouse.moveTo(tester.getCenter(button));
    await tester.pump();
    expect(lookOf(tester, button).shift, const Offset(-1, -1));
    expect(lookOf(tester, button).shadows.last.offset, const Offset(5, 5));
  });

  testWidgets('a busy control keeps the focus and does nothing', (tester) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    await pumpDesign(tester, save(focusNode: node));
    node.requestFocus();
    await tester.pump();
    await pumpDesign(tester, save(busy: true, focusNode: node));
    expect(node.hasPrimaryFocus, isTrue);
    await tester.tap(button);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(presses, 0);
    expect(tester.getSemantics(byId('button.save')), isSemantics(isEnabled: false, hasEnabledState: true));
  });

  testWidgets('a disabled control takes no focus and no press', (tester) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    await pumpDesign(tester, save(enabled: false, focusNode: node));
    node.requestFocus();
    await tester.pump();
    expect(node.hasFocus, isFalse);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(presses, 0);
  });

  testWidgets('a screen reader presses it once', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpDesign(tester, save());
    tester.semantics.tap(find.semantics.byLabel('Save'));
    expect(presses, 1);
    semantics.dispose();
  });
}
