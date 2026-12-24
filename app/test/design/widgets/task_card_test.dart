import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

import '../support.dart';

void main() {
  setUpAll(loadFonts);

  Widget card({
    TaskCardStatus status = TaskCardStatus.open,
    bool busy = false,
    bool leaving = false,
    VoidCallback? onDiscard,
    ValueChanged<bool>? onChecked,
    VoidCallback? onOpen,
    VoidCallback? onGone,
  }) => TaskCard(
    id: 'a',
    title: 'Water the plants',
    checkLabel: 'Done: Water the plants',
    meta: 'Every 2 weeks',
    chips: const [ArcadeChip.person('Julien'), ArcadeChip.place('Garage')],
    status: status,
    busy: busy,
    leaving: leaving,
    onGone: onGone,
    onOpen: onOpen ?? () {},
    onCheckedChange: onChecked,
    discardLabel: 'Discard',
    onDiscard: onDiscard ?? () {},
  );

  testWidgets('its parts have names for tests', (tester) async {
    await pumpDesign(tester, card());
    for (final id in ['row.a', 'checkbox.done.a', 'link.task.a', 'button.discard.a']) {
      expect(byId(id), findsOneWidget, reason: id);
    }
  });

  testWidgets('on a phone the chips stay on one line and Discard goes under them', (tester) async {
    await pumpDesign(tester, SizedBox(width: 307, child: card()), size: const Size(375, 700));
    expect(tester.getTopLeft(find.text('Julien')).dy, tester.getTopLeft(find.text('Garage')).dy);
    expect(tester.getTopLeft(byId('button.discard.a')).dy, greaterThan(tester.getBottomLeft(find.text('Garage')).dy));
    expect(tester.getSize(find.byType(TaskCard)).height, 160);
  });

  testWidgets('each control does its own thing', (tester) async {
    final done = <String>[];
    await pumpDesign(
      tester,
      card(
        onChecked: (value) => done.add('check $value'),
        onOpen: () => done.add('open'),
        onDiscard: () => done.add('discard'),
      ),
    );
    await tester.tap(byId('checkbox.done.a'));
    await tester.tap(byId('link.task.a'));
    await tester.tap(byId('button.discard.a'));
    await tester.pump(const Duration(seconds: 1));
    expect(done, ['check true', 'open', 'discard']);
  });

  testWidgets('a busy one does not check or discard, twice pressed or once', (tester) async {
    await pumpDesign(tester, card(busy: true, onChecked: (_) => fail('checked'), onDiscard: () => fail('discarded')));
    await tester.tap(byId('checkbox.done.a'));
    await tester.tap(byId('button.discard.a'));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a done one is struck through and has no Discard', (tester) async {
    await pumpDesign(tester, card(status: TaskCardStatus.done));
    final title = tester.widget<ArcadeText>(find.widgetWithText(ArcadeText, 'Water the plants'));
    expect(title.rule, isNotNull);
    expect(byId('button.discard.a'), findsNothing);
  });

  testWidgets('the second click of a double click does not press what has just appeared', (tester) async {
    var undone = 0;
    var status = TaskCardStatus.open;
    await pumpDesign(
      tester,
      StatefulBuilder(
        builder: (context, setState) => ArcadeButton(
          key: ValueKey(status),
          id: 'x',
          label: 'Same place',
          ignoreSecondClick: true,
          onPressed: () => setState(() => status == TaskCardStatus.open ? status = TaskCardStatus.done : undone++),
        ),
      ),
    );
    final at = tester.getCenter(byId('button.x'));
    await tester.tapAt(at);
    await tester.pump();
    await tester.tapAt(at);
    expect(status, TaskCardStatus.done);
    expect(undone, 0);
    await tester.pump(const Duration(seconds: 1));
    await tester.tapAt(at);
    expect(undone, 1);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('it folds away, then says that it has gone', (tester) async {
    var gone = false;
    Widget row({required bool leaving}) => Column(
      children: [card(leaving: leaving, onGone: () => gone = true)],
    );
    await pumpDesign(tester, row(leaving: false));
    final height = tester.getSize(find.byType(TaskCard)).height;
    await pumpDesign(tester, row(leaving: true));
    await tester.pump(const Duration(milliseconds: 130));
    expect(tester.getSize(find.byType(TaskCard)).height, inExclusiveRange(0, height));
    expect(gone, isFalse);
    await tester.pumpAndSettle();
    expect(gone, isTrue);
  });

  testWidgets('large text fits on the smallest phone', (tester) async {
    await pumpDesign(tester, SizedBox(width: 288, child: card()), size: const Size(320, 700), textScale: 2);
    expect(tester.takeException(), isNull);
  });
}
