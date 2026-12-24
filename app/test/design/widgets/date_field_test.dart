import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

import '../support.dart';

void main() {
  setUpAll(loadFonts);

  final told = <String?>[];
  final unreadable = <bool>[];
  setUp(() {
    told.clear();
    unreadable.clear();
  });

  Future<void> pump(
    WidgetTester tester, {
    String? value,
    bool busy = false,
    bool enabled = true,
    bool clearable = true,
    String? error,
    Size size = const Size(375, 700),
  }) => pumpDesign(
    tester,
    StatefulBuilder(
      builder: (context, setState) => ArcadeDateField(
        id: 'due',
        label: 'Date',
        words: frenchDate,
        today: '2026-12-02',
        value: value,
        busy: busy,
        enabled: enabled,
        clearable: clearable,
        error: error,
        onUnreadable: unreadable.add,
        onChanged: (day) {
          told.add(day);
          setState(() => value = day);
        },
      ),
    ),
    size: size,
  );

  String shown(WidgetTester tester) => tester.widget<EditableText>(find.byType(EditableText)).controller.text;

  test('a typed date is read in the order of the person, and only when it exists', () {
    for (final text in ['05/12/2026', '5/12/2026', '5.12.2026', '5 12 2026', '05122026', '2026-12-05']) {
      expect(readDate(text, dayFirst: true), '2026-12-05', reason: text);
    }
    expect(readDate('12/05/2026', dayFirst: false), '2026-12-05');
    expect(readDate('29/02/2028', dayFirst: true), '2028-02-29');
    for (final text in ['', '31/02/2026', '05/13/2026', '05/12/26', '05/12/0202', '05/12/', 'soon']) {
      expect(readDate(text, dayFirst: true), isNull, reason: text);
    }
    expect(showDate('2026-12-05', dayFirst: true), '05/12/2026');
    expect(showDate('2026-12-05', dayFirst: false), '12/05/2026');
  });

  testWidgets('digits get their slashes, and a slash can be taken away', (tester) async {
    await pump(tester);
    await tester.showKeyboard(find.byType(TextField));
    void type(String text) => tester.testTextInput.updateEditingValue(
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      ),
    );
    for (final digit in '05122026'.split('')) {
      type('${shown(tester)}$digit');
    }
    expect(shown(tester), '05/12/2026');
    expect(told, ['2026-12-05']);
    type('05/');
    type('05');
    expect(shown(tester), '05');
    type('051');
    expect(shown(tester), '05/1');
    type('05/');
    type('05//');
    expect(shown(tester), '05/');
  });

  testWidgets('what is no date is told apart from an empty field, and stays to be corrected', (tester) async {
    await pump(tester, value: '2026-12-05');
    expect(shown(tester), '05/12/2026');
    await tester.enterText(find.byType(TextField), '31/02/2026');
    expect(told, [null]);
    expect(unreadable, [true]);
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pump();
    expect(shown(tester), '31/02/2026');
    await tester.enterText(find.byType(TextField), '');
    expect(told, [null]);
    expect(unreadable, [true, false]);
    await tester.enterText(find.byType(TextField), '1-2-2027');
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pump();
    expect(told.last, '2027-02-01');
    expect(shown(tester), '01/02/2027');
  });

  testWidgets('a day is picked with a finger, and the focus comes back', (tester) async {
    await pump(tester, value: '2026-12-05');
    await tester.tap(byId('button.due.pick'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.getSemantics(byId('day.due.2026-12-05')), isSemantics(isSelected: true, label: 'Jour 2026-12-05'));
    await tester.tap(byId('button.due.next'));
    await tester.pump();
    expect(find.text('Mois 2027-01'), findsOneWidget);
    await tester.tap(byId('day.due.2027-01-09'));
    await tester.pumpAndSettle();
    expect(byId('dialog.due.pick'), findsNothing);
    expect(told, ['2027-01-09']);
    expect(shown(tester), '09/01/2027');
  });

  testWidgets('a day is picked with the keyboard, across the end of a month', (tester) async {
    await pump(tester, value: '2026-12-31');
    await tab(tester);
    await tab(tester);
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    await press(LogicalKeyboardKey.enter);
    expect(hasRing(tester, byId('day.due.2026-12-31')), isTrue);
    await press(LogicalKeyboardKey.arrowRight);
    expect(hasRing(tester, byId('day.due.2027-01-01')), isTrue);
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.pageDown);
    await press(LogicalKeyboardKey.home);
    await press(LogicalKeyboardKey.enter);
    expect(told, ['2027-02-08']);
    expect(hasRing(tester, byId('button.due.pick')), isTrue);
    await press(LogicalKeyboardKey.enter);
    await press(LogicalKeyboardKey.escape);
    expect(told, hasLength(1));
  });

  testWidgets('the calendar empties the field when it may be empty', (tester) async {
    await pump(tester, value: '2026-12-05');
    await tester.tap(byId('button.due.pick'));
    await tester.pumpAndSettle();
    await tester.tap(byId('button.due.clear'));
    await tester.pumpAndSettle();
    expect(told, [null]);
    expect(shown(tester), '');
    await pump(tester, value: '2026-12-05', clearable: false);
    await tester.tap(byId('button.due.pick'));
    await tester.pumpAndSettle();
    expect(byId('button.due.clear'), findsNothing);
    await tester.tap(byId('button.due.today'));
    await tester.pumpAndSettle();
    expect(told.last, '2026-12-02');
  });

  testWidgets('busy and disabled open nothing, and the error is said', (tester) async {
    for (final (busy, enabled) in [(true, true), (false, false)]) {
      await pump(tester, value: '2026-12-05', busy: busy, enabled: enabled, error: 'Choose a day.');
      await tester.tap(byId('button.due.pick'));
      await tester.pumpAndSettle();
      expect(byId('dialog.due.pick'), findsNothing);
    }
    expect(tester.getSemantics(byId('field.due')).getSemanticsData().hint, contains('Choose a day.'));
    expect(tester.getSemantics(byId('field.due')).getSemanticsData().hint, contains('jj/mm/aaaa'));
  });

  testWidgets('its sign stands inside the field, which takes the full width', (tester) async {
    await pump(tester, value: '2026-12-05');
    final field = tester.getRect(byId('field.due'));
    final sign = tester.getRect(byId('button.due.pick'));
    expect(field.contains(sign.center), isTrue);
    expect(tester.getSize(find.byType(Face).first).width, 375);
    expect(sign.right, 373);
    expect(sign.size, const Size(46, 42));
    expect(tester.getSemantics(byId('button.due.pick')), isSemantics(label: 'Choisir une date: Date', isButton: true));
    await tab(tester);
    expect(hasRing(tester, find.byType(ArcadeTextInput)), isTrue);
    await tab(tester);
    expect(hasRing(tester, byId('button.due.pick')), isTrue);
    expect(tester.widget<Face>(find.byType(Face).first).ringed, isFalse);
  });

  testWidgets('in a line of words it is as wide as a date', (tester) async {
    await pumpDesign(
      tester,
      Wrap(
        children: [
          const SizedBox(width: 60, height: 44),
          ArcadeDateField(
            id: 'end',
            label: 'End',
            hideLabel: true,
            words: frenchDate,
            value: '2026-12-30',
            onChanged: (_) {},
          ),
        ],
      ),
      size: const Size(375, 700),
    );
    expect(tester.getSize(find.byType(ArcadeDateField)).width, 172);
    expect(tester.getTopLeft(find.byType(ArcadeDateField)) - tester.getTopLeft(find.byType(Wrap)), const Offset(60, 0));
  });
}
