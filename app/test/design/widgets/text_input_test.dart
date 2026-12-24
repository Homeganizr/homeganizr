import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

import '../support.dart';

void main() {
  setUpAll(loadFonts);

  final input = find.byType(ArcadeTextInput);

  testWidgets('it is 46px high under its label, and a label press goes to it', (tester) async {
    await pumpDesign(
      tester,
      const SizedBox(
        width: 300,
        child: ArcadeTextInput(id: 'title', label: 'Title'),
      ),
    );
    expect(tester.getSize(find.byType(Face)), const Size(300, 46));
    await tester.tap(find.text('Title'));
    await tester.pump();
    expect(lookOf(tester, input).edge, colors.stateLit);
  });

  testWidgets('a placeholder is not a part of the name', (tester) async {
    await pumpDesign(tester, const ArcadeTextInput(id: 'title', label: 'Title', placeholder: 'What needs doing?'));
    expect(find.text('What needs doing?'), findsOneWidget);
    expect(tester.getSemantics(byId('field.title')), isSemantics(label: 'Title', isTextField: true));
  });

  testWidgets('a placeholder is no text of the page to select, and the label is', (tester) async {
    await pumpDesign(tester, const ArcadeTextInput(id: 'title', label: 'Title', placeholder: 'What needs doing?'));
    expect(SelectionContainer.maybeOf(tester.element(find.text('Title'))), isNotNull);
    expect(SelectionContainer.maybeOf(tester.element(find.text('What needs doing?'))), isNull);
  });

  testWidgets('it takes what is typed', (tester) async {
    var text = '';
    await pumpDesign(tester, ArcadeTextInput(id: 'title', label: 'Title', onChanged: (value) => text = value));
    await tester.enterText(find.byType(TextField), 'Clean gutters');
    expect(text, 'Clean gutters');
  });

  testWidgets('it says its label, its hint and its error', (tester) async {
    await pumpDesign(
      tester,
      const ArcadeTextInput(id: 'email', label: 'Email', hint: 'For signing in.', error: 'This is not an address.'),
    );
    expect(find.text('This is not an address.'), findsOneWidget);
    final field = tester.getSemantics(byId('field.email'));
    expect(field, isSemantics(isTextField: true, label: 'Email', hint: 'For signing in. This is not an address.'));
    expect(field.getSemanticsData().validationResult, SemanticsValidationResult.invalid);
    expect(byId('note.field.email'), findsOneWidget);
  });

  testWidgets('the place of an error is there before the error, without room for it', (tester) async {
    await pumpDesign(tester, const ArcadeTextInput(id: 'email', label: 'Email'));
    final height = tester.getSize(input).height;
    expect(tester.getSize(find.byType(NoteRegion)).height, 0);
    await pumpDesign(tester, const ArcadeTextInput(id: 'email', label: 'Email', error: 'A name is needed.'));
    expect(tester.getSize(input).height, greaterThan(height + 30));
  });

  testWidgets('a password is hidden until it is shown', (tester) async {
    await pumpDesign(tester, const ArcadeTextInput(id: 'p', label: 'Password', password: true, initialValue: 'secret'));
    expect(tester.widget<EditableText>(find.byType(EditableText)).obscureText, isTrue);
    expect(tester.widget<EditableText>(find.byType(EditableText)).autocorrect, isFalse);
  });

  testWidgets('several lines grow, up to eight', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await pumpDesign(tester, ArcadeTextInput(id: 'n', label: 'Notes', multiline: true, controller: controller));
    double height() => tester.getSize(find.byType(Face)).height;
    expect(height(), 96);
    controller.text = 'a\n' * 5;
    await tester.pump();
    final six = height();
    expect(six, greaterThan(140));
    controller.text = 'a\n' * 30;
    await tester.pump();
    expect(height(), closeTo(8 * 16 * 1.45 + 22, 9));
  });

  testWidgets('a busy one keeps the focus and does not change; a disabled one takes none', (tester) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    await pumpDesign(tester, ArcadeTextInput(id: 'a', label: 'A', focusNode: node));
    node.requestFocus();
    await tester.pump();
    await pumpDesign(tester, ArcadeTextInput(id: 'a', label: 'A', focusNode: node, busy: true));
    expect(node.hasFocus, isTrue);
    expect(tester.widget<EditableText>(find.byType(EditableText)).readOnly, isTrue);
    await pumpDesign(tester, ArcadeTextInput(id: 'a', label: 'A', focusNode: node, enabled: false));
    await tester.pump();
    expect(node.hasFocus, isFalse);
  });

  testWidgets('a screen reader hears that a busy or fixed one is read-only, and not that it is disabled', (
    tester,
  ) async {
    for (final (busy, readOnly) in [(false, false), (true, false), (false, true)]) {
      await pumpDesign(tester, ArcadeTextInput(id: 'a', label: 'A', busy: busy, readOnly: readOnly));
      expect(
        tester.getSemantics(byId('field.a')),
        isSemantics(isTextField: true, isEnabled: true, isReadOnly: busy || readOnly),
      );
    }
  });

  testWidgets('the app that moves the focus to it leaves the caret; the Tab key selects its text', (tester) async {
    final node = FocusNode();
    final text = TextEditingController(text: 'sam@example.test');
    addTearDown(node.dispose);
    addTearDown(text.dispose);
    await pumpDesign(tester, ArcadeTextInput(id: 'a', label: 'A', focusNode: node, controller: text));
    text.selection = const TextSelection.collapsed(offset: 3);
    node.requestFocus();
    await tester.pump();
    expect(text.selection, const TextSelection.collapsed(offset: 3));
    node.unfocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(node.hasFocus, isTrue);
    expect(text.selection.textInside(text.text), 'sam@example.test');
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('the click that gives a value to copy the focus selects all of it; the next one puts the caret', (
    tester,
  ) async {
    final text = TextEditingController(text: 'https://house.example/mcp');
    addTearDown(text.dispose);
    await pumpDesign(tester, ArcadeTextInput(id: 'a', label: 'A', readOnly: true, controller: text));
    for (final all in [true, false]) {
      await tester.tap(find.byType(TextField), kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(seconds: 1));
      expect(text.selection.textInside(text.text), all ? text.text : '');
    }
  }, variant: TargetPlatformVariant.desktop());

  testWidgets('a finger that gives a value to copy the focus selects all of it', (tester) async {
    final text = TextEditingController(text: 'https://house.example/mcp');
    addTearDown(text.dispose);
    await pumpDesign(tester, ArcadeTextInput(id: 'a', label: 'A', readOnly: true, controller: text));
    await tester.tap(find.byType(TextField));
    await tester.pump(const Duration(seconds: 1));
    expect(text.selection.textInside(text.text), text.text);
  }, variant: TargetPlatformVariant.mobile());

  testWidgets('large text fits', (tester) async {
    await pumpDesign(
      tester,
      const SizedBox(
        width: 280,
        child: ArcadeTextInput(id: 'a', label: 'Title', initialValue: 'Clean gutters'),
      ),
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(Face)).height, greaterThan(60));
  });

  testWidgets('a mouse gives it the focus as the button goes down, and holding keeps it', (tester) async {
    await pumpDesign(
      tester,
      const SizedBox(
        width: 300,
        child: ArcadeTextInput(id: 'title', label: 'Title'),
      ),
    );
    final at = tester.getCenter(find.byType(TextField));
    final mouse = await mouseAt(tester, at);
    await mouse.down(at);
    await tester.pump();
    expect(hasRing(tester, input), isTrue);
    // The selection of the page's text would take the focus after 100 ms.
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 400));
    expect(hasRing(tester, input), isTrue);
    expect(lookOf(tester, input).edge, colors.stateLit);
    await mouse.up();
    await tester.pump(const Duration(milliseconds: 400));
    expect(hasRing(tester, input), isTrue);
  });

  testWidgets('a finger that scrolls the page over it gives it no focus', (tester) async {
    await pumpDesign(
      tester,
      const Column(
        children: [
          ArcadeTextInput(id: 'title', label: 'Title'),
          SizedBox(height: 2000),
        ],
      ),
      scrolls: true,
    );
    await tester.drag(find.byType(TextField), const Offset(0, -20));
    await tester.pumpAndSettle();
    expect(hasRing(tester, input), isFalse);
  });

  testWidgets('its caret is as high as the letters of a browser', (tester) async {
    for (final (look, scale, height) in [
      (TextInputLook.plain, 1.0, 20.0),
      (TextInputLook.title, 1.0, 22.0),
      (TextInputLook.plain, 2.0, 39.0),
    ]) {
      await pumpDesign(
        tester,
        ArcadeTextInput(id: 'title', label: 'Title', look: look),
        textScale: scale,
      );
      expect(tester.widget<TextField>(find.byType(TextField)).cursorHeight, height);
    }
  });

  testWidgets('its note leaves its ring whole', (tester) async {
    await pumpDesign(tester, const ArcadeTextInput(id: 'name', label: 'Name', error: 'A name is needed.'));
    expect(tester.getTopLeft(find.byType(Note)).dy, tester.getBottomLeft(find.byType(Face).first).dy + 6);
  });

  testWidgets('a reason that stands elsewhere is heard with the field and not drawn', (tester) async {
    await pumpDesign(tester, const ArcadeTextInput(id: 'email', label: 'Email', invalidBecause: 'This is not right.'));
    expect(find.byType(Note), findsNothing);
    final field = tester.getSemantics(byId('field.email')).getSemanticsData();
    expect(field.hint, 'This is not right.');
    expect(field.validationResult, SemanticsValidationResult.invalid);
  });

  group('a search field', () {
    final typed = <String>[];
    final node = FocusNode();
    tearDownAll(node.dispose);
    Future<void> pump(WidgetTester tester, {bool busy = false}) {
      typed.clear();
      return pumpDesign(
        tester,
        ArcadeTextInput(
          id: 'find',
          label: 'Find',
          prefix: ArcadeIcons.search,
          focusNode: node,
          initialValue: 'drill',
          busy: busy,
          onChanged: typed.add,
        ),
        size: const Size(375, 700),
      );
    }

    String shown(WidgetTester tester) => tester.widget<EditableText>(find.byType(EditableText)).controller.text;
    Finder clear() => byId('button.find.clear');

    test('its sign is a cross over the whole grid', () {
      expect(parseSvgPath(ArcadeIcons.clear.d).getBounds(), const Rect.fromLTRB(1, 1, 15, 15));
    });

    testWidgets('has a sign with a name while it has text', (tester) async {
      await pump(tester);
      expect(tester.getSemantics(clear()), isSemantics(label: 'Clear text', isButton: true));
      await tester.enterText(find.byType(TextField), '');
      await tester.pump();
      expect(clear(), findsNothing);
      await pump(tester, busy: true);
      expect(clear(), findsNothing);
    });

    for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
      testWidgets('is emptied by a press of a $kind, and never loses the focus', (tester) async {
        await pump(tester);
        node.requestFocus();
        await tester.pump();
        final lost = <bool>[];
        void watch() => lost.add(!node.hasFocus);
        node.addListener(watch);
        await tester.tap(clear(), kind: kind);
        await tester.pumpAndSettle();
        node.removeListener(watch);
        expect((shown(tester), node.hasFocus), ('', true));
        expect(typed, ['']);
        expect(lost, isNot(contains(true)));
        expect(clear(), findsNothing);
      });
    }

    testWidgets('gets the focus from its sign, by a press and by the keyboard', (tester) async {
      await pump(tester);
      await tester.tap(clear());
      await tester.pumpAndSettle();
      expect((shown(tester), node.hasFocus), ('', true));
      await tester.enterText(find.byType(TextField), 'saw');
      await tester.pump();
      await tab(tester);
      expect(hasRing(tester, clear()), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect((shown(tester), node.hasFocus), ('', true));
    });
  });
}
