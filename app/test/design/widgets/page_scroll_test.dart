import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

import '../support.dart';

void main() {
  late ScrollController scroll;

  Future<void> pump(WidgetTester tester, {bool autofocus = false, String text = ''}) async {
    scroll = ScrollController();
    addTearDown(scroll.dispose);
    tester.view
      ..physicalSize = const Size(800, 600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: arcadeTheme(),
        home: Scaffold(
          body: PageScroll(
            controller: scroll,
            child: Column(
              children: [
                const ArcadeText('Words of the page', style: TextStyle(fontSize: 16, height: 1.5)),
                ArcadeButton(id: 'save', label: 'Save', onPressed: () {}),
                ArcadeTextInput(id: 'title', label: 'Title', initialValue: text, autofocus: autofocus),
                const SizedBox(height: 3000),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<double> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
    return scroll.offset;
  }

  // The keys are those of a computer.
  const computer = TargetPlatformVariant({TargetPlatform.linux, TargetPlatform.macOS});

  testWidgets('the page keys scroll it from the start', (tester) async {
    await pump(tester);
    expect(await press(tester, LogicalKeyboardKey.pageDown), greaterThan(400));
    expect(await press(tester, LogicalKeyboardKey.end), scroll.position.maxScrollExtent);
    expect(await press(tester, LogicalKeyboardKey.home), 0);
  }, variant: computer);

  testWidgets('and after a click on the words or on an empty part of the page', (tester) async {
    await pump(tester);
    for (final at in [tester.getCenter(find.text('Words of the page')), const Offset(700, 500)]) {
      await tester.tap(byId('button.save'), kind: PointerDeviceKind.mouse);
      await tester.tapAt(at, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 400));
      expect(await press(tester, LogicalKeyboardKey.pageDown), greaterThan(400));
      expect(await press(tester, LogicalKeyboardKey.end), scroll.position.maxScrollExtent);
      expect(await press(tester, LogicalKeyboardKey.home), 0);
    }
  }, variant: computer);

  testWidgets('it is no stop for Tab, and leaves the focus to a control that asks for it', (tester) async {
    await pump(tester);
    await tab(tester);
    expect(hasRing(tester, byId('button.save')), isTrue);
    await tester.pumpWidget(const SizedBox());
    await pump(tester, autofocus: true);
    await tester.pump();
    expect(hasRing(tester, find.byType(ArcadeTextInput)), isTrue);
  });

  testWidgets('Home and End stay with a field that is being filled in', (tester) async {
    await pump(tester, text: 'Clean gutters');
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(await press(tester, LogicalKeyboardKey.end), 0);
  }, variant: computer);

  testWidgets('above the keyboard a field shows whole, and a tap beside it closes the keyboard', (tester) async {
    for (final multiline in [false, true]) {
      tester.view
        ..physicalSize = const Size(402, 874)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final node = FocusNode();
      addTearDown(node.dispose);
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: arcadeTheme(),
          home: Scaffold(
            body: PageScroll(
              child: Column(
                children: [
                  const SizedBox(height: 700),
                  ArcadeTextInput(id: 'title', label: 'Title', multiline: multiline, focusNode: node),
                  const SizedBox(height: 1000),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(TextField));
      tester.view.viewInsets = const FakeViewPadding(bottom: 328);
      await tester.pumpAndSettle();
      final field = find.byType(ArcadeTextInput);
      expect(tester.getBottomLeft(field).dy, lessThanOrEqualTo(874 - 328 - 6));
      expect(tester.getTopLeft(field).dy, greaterThanOrEqualTo(0));

      await tester.tapAt(tester.getTopLeft(field) - const Offset(-20, 60));
      await tester.pump();
      expect(node.hasFocus, isFalse);
      tester.view.resetViewInsets();
    }
  });

  testWidgets('when the focused control goes away or is disabled, the page takes the focus, not a field', (
    tester,
  ) async {
    for (final gone in [true, false]) {
      final field = FocusNode();
      addTearDown(field.dispose);
      var there = true;
      late StateSetter change;
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: arcadeTheme(),
          home: Scaffold(
            body: PageScroll(
              child: StatefulBuilder(
                builder: (context, setState) {
                  change = setState;
                  return Column(
                    children: [
                      ArcadeTextInput(id: 'title', label: 'Title', focusNode: field),
                      if (there || !gone) ArcadeButton(id: 'done', label: 'Done', onPressed: there ? () {} : null),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(TextField));
      await tester.pump();
      await tester.tap(byId('button.done'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(field.hasFocus, isFalse);
      var came = false;
      field.addListener(() => came |= field.hasFocus);
      change(() => there = false);
      await tester.pumpAndSettle();
      expect(came, isFalse);
      expect(FocusManager.instance.primaryFocus!.debugLabel, 'page');
    }
  });

  testWidgets('its grid fills the window under a short page', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: arcadeTheme(),
        home: const Scaffold(body: PageScroll(child: SizedBox(height: 40))),
      ),
    );
    expect(tester.getSize(find.byType(PageGrid)), const Size(800, 600));
  });
}
