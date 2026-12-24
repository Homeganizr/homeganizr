import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

import '../support.dart';

void main() {
  const options = [
    SegmentedOption('all', 'Everyone'),
    SegmentedOption('mine', 'Mine'),
    SegmentedOption('off', 'Off', disabled: true),
    SegmentedOption('sam', 'Sam'),
  ];

  Widget who(List<String> chosen, {bool busy = false}) {
    var value = 'mine';
    return StatefulBuilder(
      builder: (context, setState) => SegmentedControl(
        id: 'who',
        legend: 'Who',
        value: value,
        busy: busy,
        options: options,
        onChanged: (next) => setState(() {
          value = next;
          chosen.add(next);
        }),
      ),
    );
  }

  testWidgets('it is one stop for Tab, and the arrows move the choice round, past what is off', (tester) async {
    final chosen = <String>[];
    await pumpDesign(tester, who(chosen));
    await tab(tester);
    expect(hasRing(tester, byId('choice.who.mine')), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(chosen, ['sam', 'all', 'sam']);
    expect(hasRing(tester, byId('choice.who.sam')), isTrue);
  });

  testWidgets('the chosen key is latched and lit', (tester) async {
    await pumpDesign(tester, who([]));
    expect(lookOf(tester, byId('choice.who.mine')).shift, const Offset(4, 4));
    expect(lookOf(tester, byId('choice.who.mine')).edge, colors.stateLit);
    expect(lookOf(tester, byId('choice.who.all')).shift, Offset.zero);
    expect(
      tester.getSemantics(byId('choice.who.mine')),
      isSemantics(label: 'Mine', isChecked: true, isInMutuallyExclusiveGroup: true),
    );
  });

  testWidgets('a busy one keeps its choice and does nothing', (tester) async {
    final chosen = <String>[];
    await pumpDesign(tester, who(chosen, busy: true));
    await tester.tap(byId('choice.who.all'));
    await tab(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(chosen, isEmpty);
    expect(lookOf(tester, byId('choice.who.mine')).edge, colors.stateLit);
  });

  testWidgets('several can be chosen, each its own stop', (tester) async {
    var values = {'mo'};
    await pumpDesign(
      tester,
      StatefulBuilder(
        builder: (context, setState) => SegmentedControl.multiple(
          id: 'days',
          legend: 'Days',
          look: SegmentedLook.days,
          values: values,
          onValuesChanged: (next) => setState(() => values = next),
          options: const [
            SegmentedOption('mo', 'Mo', semanticLabel: 'Monday'),
            SegmentedOption('tu', 'Tu'),
          ],
        ),
      ),
    );
    await tester.tap(byId('choice.days.tu'));
    await tester.pump(const Duration(seconds: 1));
    expect(values, {'mo', 'tu'});
    await tester.tap(byId('choice.days.mo'));
    await tester.pump(const Duration(seconds: 1));
    expect(values, {'tu'});
    expect(tester.getSemantics(byId('choice.days.mo')), isSemantics(label: 'Monday', isChecked: false));
  });

  testWidgets('a row that is too long scrolls to the key that has the focus', (tester) async {
    var value = 'k0';
    await pumpDesign(
      tester,
      SizedBox(
        width: 200,
        child: StatefulBuilder(
          builder: (context, setState) => SegmentedControl(
            id: 'rooms',
            legend: 'Rooms',
            small: true,
            scroll: true,
            value: value,
            onChanged: (next) => setState(() => value = next),
            options: [for (var i = 0; i < 9; i++) SegmentedOption('k$i', 'Room $i')],
          ),
        ),
      ),
    );
    await tab(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(value, 'k8');
    final row = tester.getRect(find.byType(SegmentedControl));
    expect(tester.getRect(byId('choice.rooms.k8')).right, lessThanOrEqualTo(row.right));
  });
}
