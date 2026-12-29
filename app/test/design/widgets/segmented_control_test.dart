import 'package:flutter/gestures.dart';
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

  testWidgets('a colour stands beside its name, and says nothing of its own', (tester) async {
    await pumpDesign(
      tester,
      SegmentedControl(
        id: 'colour',
        legend: 'Colour',
        value: 'lime',
        options: const [
          SegmentedOption('lime', 'Lime', mark: MemberColor.lime),
          SegmentedOption('sky', 'Sky blue', mark: MemberColor.sky),
        ],
        onChanged: (_) {},
      ),
    );
    expect(tester.getSemantics(byId('choice.colour.sky')), isSemantics(label: 'Sky blue', isChecked: false));
    final painted = [
      for (final box in tester.widgetList<DecoratedBox>(
        find.descendant(of: byId('choice.colour.sky'), matching: find.byType(DecoratedBox)),
      ))
        if (box.decoration case BoxDecoration(:final color?)) color,
      for (final box in tester.widgetList<ColoredBox>(
        find.descendant(of: byId('choice.colour.sky'), matching: find.byType(ColoredBox)),
      ))
        box.color,
    ];
    expect(painted, contains(MemberColor.sky.of(colors)));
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

  group('a row that scrolls, with a mouse', () {
    Future<(List<String>, ScrollPosition, ScrollPosition)> pumpRow(WidgetTester tester, {int keys = 12}) async {
      final chosen = <String>[];
      await pumpDesign(
        tester,
        size: const Size(400, 300),
        scrolls: true,
        Column(
          children: [
            SegmentedControl(
              id: 'room',
              legend: 'Room',
              scroll: true,
              value: 'r0',
              options: [for (var i = 0; i < keys; i++) SegmentedOption('r$i', 'Room $i')],
              onChanged: chosen.add,
            ),
            const SizedBox(height: 900),
          ],
        ),
      );
      await tester.pumpAndSettle();
      ScrollPosition position(Axis axis) => tester
          .stateList<ScrollableState>(find.byType(Scrollable))
          .firstWhere((state) => axisDirectionToAxis(state.axisDirection) == axis)
          .position;
      return (chosen, position(Axis.horizontal), position(Axis.vertical));
    }

    Future<void> wheel(WidgetTester tester, double dy) async {
      final mouse = TestPointer(1, PointerDeviceKind.mouse)..hover(tester.getCenter(byId('choice.room')));
      await tester.sendEventToBinding(mouse.scroll(Offset(0, dy)));
      await tester.pumpAndSettle();
    }

    testWidgets('the wheel moves the row while it can, then the page', (tester) async {
      final (_, row, page) = await pumpRow(tester);
      await wheel(tester, 100);
      expect((row.pixels, page.pixels), (100, 0));
      await wheel(tester, -500);
      expect((row.pixels, page.pixels), (0, 0));
      // At its start the row cannot go back, so the page has the turn. It is at its top and stays there.
      await wheel(tester, -100);
      expect(row.pixels, 0);
      await wheel(tester, 10000);
      expect((row.pixels, page.pixels), (row.maxScrollExtent, 0));
      await wheel(tester, 100);
      expect(row.pixels, row.maxScrollExtent);
      expect(page.pixels, 100);
    });

    testWidgets('over a row that fits, the wheel scrolls the page', (tester) async {
      final (_, row, page) = await pumpRow(tester, keys: 2);
      await wheel(tester, 100);
      expect((row.pixels, page.pixels), (0, 100));
    });

    testWidgets('it can be dragged from a key, which is then not pressed; a click still presses', (tester) async {
      final (chosen, row, _) = await pumpRow(tester);
      await tester.drag(byId('choice.room.r2'), const Offset(-120, 0), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(row.pixels, greaterThan(100));
      expect(chosen, isEmpty);
      await tester.tap(byId('choice.room.r3'), kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(seconds: 1));
      expect(chosen, ['r3']);
      // A shake of the hand is still a click.
      final dragged = row.pixels;
      await tester.drag(byId('choice.room.r2'), const Offset(3, 0), kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(seconds: 1));
      expect(chosen, ['r3', 'r2']);
      expect(row.pixels, dragged);
      await tester.tap(byId('choice.room.r3'));
      await tester.pumpAndSettle();
      expect(chosen, ['r3', 'r2', 'r3']);
    });
  });
}
