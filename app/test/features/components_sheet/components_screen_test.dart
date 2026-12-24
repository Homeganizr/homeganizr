import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:homeganizr/features/components_sheet/components_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../../design/support.dart';

Future<void> _pump(WidgetTester tester, Size size, {double textScale = 1, EdgeInsets safe = EdgeInsets.zero}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: arcadeTheme(),
      home: MediaQuery(
        data: MediaQueryData(size: size, textScaler: TextScaler.linear(textScale), padding: safe),
        child: const ComponentsScreen(),
      ),
    ),
  );
}

void main() {
  setUpAll(loadFonts);

  for (final (width, height) in const [
    (260.0, 640.0),
    (320.0, 700.0),
    (375.0, 812.0),
    (768.0, 1024.0),
    (1280.0, 800.0),
  ]) {
    for (final textScale in const [1.0, 1.3, 2.0]) {
      testWidgets('every word has its room in ${width}x$height with text x$textScale', (tester) async {
        await _pump(tester, Size(width, height), textScale: textScale);
        expect(tester.takeException(), isNull);
        expectWordsApart(tester);
      });
    }
  }

  testWidgets('it has the groups of the React sheet, in the same order, then its own', (tester) async {
    await _pump(tester, const Size(1280, 800));
    final titles = [
      for (final header in tester.widgetList<ExplainedHeader>(find.byType(ExplainedHeader))) header.title,
    ];
    expect(titles.take(18), [
      'Colour',
      'Type',
      'Buttons',
      'Complete control',
      'Toggle',
      'Segmented control',
      'Option cards',
      'Input and select',
      'Chips',
      'Task row',
      'Undo window',
      'New version',
      'Empty state',
      'Section header',
      'Navigation',
      'Dialog',
      'Schedule sentence',
      'Busy',
    ]);
  });

  testWidgets('a name for tests is used once', (tester) async {
    await _pump(tester, const Size(1280, 800));
    final ids = [
      for (final widget in tester.widgetList<Semantics>(find.byType(Semantics))) ?widget.properties.identifier,
    ];
    final seen = <String>{};
    expect(ids.where((id) => !seen.add(id)), isEmpty);
  });

  testWidgets('the list of the parts goes to a part, and stays in sight', (tester) async {
    await _pump(tester, const Size(1280, 800));
    final entry = byId('link.sheet.dialog');
    final before = tester.getTopLeft(entry).dy;
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(byId('heading.dialog')).dy, inInclusiveRange(0, 60));
    expect(tester.getTopLeft(entry).dy, inExclusiveRange(0, before));
  });

  testWidgets('it keeps clear of the parts of a phone that hide the screen', (tester) async {
    await _pump(tester, const Size(375, 812), safe: const EdgeInsets.only(top: 59, bottom: 34));
    expect(tester.getTopLeft(find.byType(Logo)).dy, greaterThan(59 + 20));
  });

  testWidgets('the busy sample answers once, however often it is pressed', (tester) async {
    await _pump(tester, const Size(1280, 800));
    final save = byId('button.try-busy');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pump();
    expect(tester.getSemantics(save), isSemantics(isEnabled: false));
    await tester.tap(save);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(tester.getSemantics(save), isSemantics(isEnabled: true));
  });

  testWidgets('its dialog opens and closes with the keyboard', (tester) async {
    await _pump(tester, const Size(375, 812));
    final open = byId('button.open-dialog');
    await tester.ensureVisible(open);
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(byId('dialog.delete'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(byId('dialog.delete'), findsNothing);
  });

  testWidgets('the task to try folds away after its time, and comes back', (tester) async {
    await _pump(tester, const Size(375, 812));
    final check = byId('checkbox.done.live');
    final row = byId('row.live');
    await tester.ensureVisible(check);
    final height = tester.getSize(row).height;
    await tester.tap(check);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 5900));
    expect(byId('button.undo.live'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 130));
    expect(tester.getSize(row).height, inExclusiveRange(1, height));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.getSize(row).height, 0);
    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pumpAndSettle();
    expect(tester.getSize(row).height, height);
    expect(byId('button.undo.live'), findsNothing);
  });
}
