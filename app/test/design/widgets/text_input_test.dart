import 'package:flutter/semantics.dart';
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

  testWidgets('its note stands right under it', (tester) async {
    await pumpDesign(tester, const ArcadeTextInput(id: 'name', label: 'Name', error: 'A name is needed.'));
    expect(tester.getTopLeft(find.byType(Note)).dy, tester.getBottomLeft(find.byType(Face).first).dy);
  });

  testWidgets('a reason that stands elsewhere is heard with the field and not drawn', (tester) async {
    await pumpDesign(tester, const ArcadeTextInput(id: 'email', label: 'Email', invalidBecause: 'This is not right.'));
    expect(find.byType(Note), findsNothing);
    final field = tester.getSemantics(byId('field.email')).getSemanticsData();
    expect(field.hint, 'This is not right.');
    expect(field.validationResult, SemanticsValidationResult.invalid);
  });
}
