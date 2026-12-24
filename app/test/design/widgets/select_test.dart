import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

import '../support.dart';

void main() {
  final select = find.byType(ArcadeSelect);

  Widget room(List<String> chosen, {bool busy = false}) {
    var value = 'Garage';
    return StatefulBuilder(
      builder: (context, setState) => ArcadeSelect(
        id: 'room',
        label: 'Room',
        value: value,
        busy: busy,
        onChanged: (next) => setState(() {
          value = next;
          chosen.add(next);
        }),
        options: const [SelectOption('Garage'), SelectOption('Kitchen'), SelectOption('Attic'), SelectOption('Garden')],
      ),
    );
  }

  testWidgets('a press opens the list, and a press on an option chooses it', (tester) async {
    final chosen = <String>[];
    await pumpDesign(tester, room(chosen));
    expect(tester.getSemantics(byId('select.room')), isSemantics(label: 'Room', value: 'Garage', isButton: true));
    await tester.tap(select);
    await tester.pumpAndSettle();
    expect(byId('select.room.list'), findsOneWidget);
    expect(tester.getSemantics(byId('select.room.Garage')), isSemantics(isChecked: true));
    await tester.tap(find.text('Attic').last);
    await tester.pumpAndSettle();
    expect(chosen, ['Attic']);
    expect(byId('select.room.list'), findsNothing);
  });

  testWidgets('the keyboard opens, moves, finds and chooses', (tester) async {
    final chosen = <String>[];
    await pumpDesign(tester, room(chosen));
    await tab(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(byId('select.room.list'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(chosen, ['Kitchen']);

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(seconds: 1));
    expect(chosen, ['Kitchen', 'Garden']);
  });

  testWidgets('Escape closes the list and changes nothing; so does a press beside it', (tester) async {
    final chosen = <String>[];
    await pumpDesign(tester, room(chosen));
    await tab(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(byId('select.room.list'), findsNothing);
    expect(hasRing(tester, select), isTrue);

    await tester.tap(select);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(byId('select.room.list'), findsNothing);
    expect(chosen, isEmpty);
  });

  testWidgets('a busy one does not open', (tester) async {
    await pumpDesign(tester, room([], busy: true));
    await tester.tap(select);
    await tab(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(byId('select.room.list'), findsNothing);
  });

  testWidgets('at the foot of the window the list opens upwards, inside the window', (tester) async {
    await pumpDesign(
      tester,
      Align(alignment: Alignment.bottomRight, child: room([])),
      size: const Size(375, 500),
    );
    await tester.tap(select);
    await tester.pumpAndSettle();
    final list = tester.getRect(byId('select.room.list'));
    expect(list.bottom, lessThan(tester.getRect(select).top));
    expect(list.right, lessThanOrEqualTo(375));
    expect(tester.takeException(), isNull);
  });
}
