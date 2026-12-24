import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

import '../support.dart';

void main() {
  Widget kind(List<String> chosen, {bool busy = false}) {
    String? value = 'one';
    return StatefulBuilder(
      builder: (context, setState) => OptionCards(
        id: 'kind',
        legend: 'Kind of task',
        value: value,
        busy: busy,
        onChanged: (next) => setState(() {
          value = next;
          chosen.add(next);
        }),
        options: const [
          OptionCard('one', title: 'One-off', text: 'Happens once.'),
          OptionCard('two', title: 'Repeats', text: 'The clock restarts on the day it actually gets done.'),
        ],
      ),
    );
  }

  testWidgets('a press and an arrow key choose', (tester) async {
    final chosen = <String>[];
    await pumpDesign(tester, kind(chosen));
    await tester.tap(byId('choice.kind.two'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(chosen, ['two', 'one']);
    expect(lookOf(tester, byId('choice.kind.one')).edge, colors.stateLit);
    expect(tester.getSemantics(byId('choice.kind.one')), isSemantics(label: 'One-off Happens once.', isChecked: true));
  });

  testWidgets('side by side they are as high as each other; on a phone they stack', (tester) async {
    await pumpDesign(tester, kind([]));
    expect(tester.getSize(byId('choice.kind.one')).height, tester.getSize(byId('choice.kind.two')).height);
    await pumpDesign(tester, kind([]), size: const Size(375, 700), textScale: 2);
    expect(
      tester.getTopLeft(byId('choice.kind.two')).dy,
      greaterThan(tester.getBottomLeft(byId('choice.kind.one')).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a busy one does nothing', (tester) async {
    final chosen = <String>[];
    await pumpDesign(tester, kind(chosen, busy: true));
    await tester.tap(byId('choice.kind.two'));
    await tester.pumpAndSettle();
    expect(chosen, isEmpty);
  });
}
