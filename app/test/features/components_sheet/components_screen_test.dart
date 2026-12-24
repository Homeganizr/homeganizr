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

  for (final (size, textScale) in const [
    (Size(320, 700), 1.0),
    (Size(375, 812), 1.0),
    (Size(375, 812), 2.0),
    (Size(768, 1024), 1.0),
    (Size(1280, 800), 1.0),
    (Size(1280, 800), 2.0),
  ]) {
    testWidgets('everything fits in ${size.width}x${size.height} with text x$textScale', (tester) async {
      await _pump(tester, size, textScale: textScale);
      expect(tester.takeException(), isNull);
    });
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
}
