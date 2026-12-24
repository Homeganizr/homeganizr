import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

import '../support.dart';

void main() {
  setUpAll(loadFonts);

  test('a whole number is read, and nothing else', () {
    expect(wholeNumber(' 12 '), 12);
    expect(wholeNumber('0'), 0);
    for (final bad in ['', '1.5', '-1', '1e3', 'abc', '99999999999999999999']) {
      expect(wholeNumber(bad), isNull, reason: bad);
    }
    expect(
      [
        for (final text in ['0', '1', '999', '1000']) wholeNumber(text, min: 1, max: 999),
      ],
      [null, 1, 999, null],
    );
  });

  testWidgets('it hands out what was typed and corrects nothing', (tester) async {
    final typed = <String>[];
    await pumpDesign(
      tester,
      ArcadeNumberField(id: 'every', label: 'Every', min: 1, max: 999, value: '2', onChanged: typed.add),
    );
    for (final text in ['', '1.5', '5000']) {
      await tester.enterText(find.byType(TextField), text);
    }
    expect(typed, ['', '1.5', '5000']);
    expect(find.text('5000'), findsOneWidget);
    expect(tester.getSize(find.byType(Face)).width, 76);
  });

  testWidgets('the arrows count, and stop at the limits', (tester) async {
    final typed = <String>[];
    await pumpDesign(
      tester,
      ArcadeNumberField(id: 'every', label: 'Every', min: 1, max: 3, value: '2', onChanged: typed.add),
    );
    await tester.tap(find.byType(TextField));
    for (final key in [
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowDown,
    ]) {
      await tester.sendKeyEvent(key);
    }
    expect(typed, ['3', '2', '1']);
  });

  testWidgets('it follows a new value, says its error, and does not change while busy', (tester) async {
    Widget field(String value, {bool busy = false, String? error}) => ArcadeNumberField(
      id: 'every',
      label: 'Every',
      unitText: 'days',
      value: value,
      busy: busy,
      error: error,
      onChanged: (_) => fail('it changed'),
    );
    await pumpDesign(tester, field('2'));
    await pumpDesign(tester, field('7', busy: true, error: 'From 1 to 999.'));
    expect(find.text('7'), findsOneWidget);
    expect(find.text('days'), findsOneWidget);
    expect(byId('note.field.every'), findsOneWidget);
    final data = tester.getSemantics(byId('field.every')).getSemanticsData();
    expect(data.label, 'Every');
    expect(data.validationResult, SemanticsValidationResult.invalid);
    await tester.tap(find.byType(TextField));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    expect(find.text('7'), findsOneWidget);
  });
}
