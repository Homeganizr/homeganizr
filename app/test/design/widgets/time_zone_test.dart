import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/device/time_zones.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

import '../support.dart';

void main() {
  testWidgets('the row says the zone in words beside its key', (tester) async {
    await pumpDesign(
      tester,
      TimeZoneRow(
        'Your days follow',
        strong: 'Paris',
        action: ArcadeButton(id: 'change', label: 'Change', size: ButtonSize.sm, onPressed: () {}),
      ),
    );
    expect(find.text('Your days follow Paris'), findsOneWidget);
    expect(byId('button.change'), findsOneWidget);
  });

  testWidgets('its key has 44px for a finger, and the row is 34px high', (tester) async {
    var pressed = 0;
    await pumpDesign(
      tester,
      Padding(
        padding: const EdgeInsets.all(10),
        child: TimeZoneRow(
          'Your days follow',
          action: ArcadeButton(
            id: 'change',
            label: 'Change',
            size: ButtonSize.sm,
            tallTarget: true,
            onPressed: () => pressed++,
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byType(TimeZoneRow)).height, 34);
    final key = tester.getRect(find.byType(Face));
    await tester.tapAt(key.topCenter - const Offset(0, 4));
    await tester.tapAt(key.bottomCenter + const Offset(0, 4));
    await tester.pumpAndSettle();
    expect(pressed, 2);
  });

  testWidgets('the picker offers the name that the device reported, first', (tester) async {
    String? chosen;
    await pumpDesign(
      tester,
      TimeZonePicker(
        label: 'Time zone',
        zones: const ['Europe/London', 'Europe/Paris'],
        value: 'Europe/Paris',
        alternate: const SelectOption('Europe/Kyiv', 'Europe/Kiev'),
        searchLabel: 'Search time zones',
        noMatch: 'No time zone matches.',
        matches: (name, typed) => name.toLowerCase().contains(typed.toLowerCase()),
        onChanged: (value) => chosen = value,
      ),
    );
    await tester.tap(byId('select.time-zone'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Europe/Kiev').last);
    await tester.pumpAndSettle();
    expect(chosen, 'Europe/Kyiv');
  });

  group('the search at the top of the list', () {
    final chosen = <String>[];
    setUp(chosen.clear);

    Future<void> open(WidgetTester tester) async {
      await pumpDesign(
        tester,
        TimeZonePicker(
          label: 'Time zone',
          zones: const ['America/New_York', 'America/Sao_Paulo', 'Europe/Paris'],
          value: 'Europe/Paris',
          searchLabel: 'Search time zones',
          noMatch: 'No time zone matches.',
          matches: zoneMatches,
          onChanged: chosen.add,
        ),
      );
      await tab(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
    }

    Finder field() => find.descendant(of: byId('field.time-zone.search'), matching: find.byType(TextField));

    testWidgets('takes the focus and narrows the list, without capitals, accents or "_" mattering', (tester) async {
      await open(tester);
      expect(tester.widget<TextField>(field()).focusNode!.hasFocus, isTrue);
      for (final typed in ['NEW york', 'néw_Y']) {
        await tester.enterText(field(), typed);
        await tester.pumpAndSettle();
        expect(byId('select.time-zone.America/New_York'), findsOneWidget);
        expect(byId('select.time-zone.Europe/Paris'), findsNothing);
      }
      await tester.enterText(field(), 'atlantis');
      await tester.pumpAndSettle();
      expect(find.text('No time zone matches.'), findsOneWidget);
      expect(byId('select.time-zone.list'), findsNothing);
    });

    // In a browser, a list that gets shorter and jumps to its top in one step leaves the places of its screen reader
    // nodes where they were, and a press there misses the option. A widget test has no browser: it checks that each
    // search has a list of its own, which starts at the top.
    testWidgets('each search has a new list, so that a pasted word leaves no old places behind', (tester) async {
      await open(tester);
      final list = find.descendant(of: byId('select.time-zone.list'), matching: find.byType(Scrollable));
      final before = tester.state(list);
      await tester.enterText(field(), 'paris');
      await tester.pumpAndSettle();
      expect(tester.state(list), isNot(same(before)));
      await tester.tap(byId('select.time-zone.Europe/Paris'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(byId('select.time-zone.list'), findsNothing);
    });

    testWidgets('by keyboard: arrows move, Enter chooses, the focus goes back to the select', (tester) async {
      await open(tester);
      await tester.enterText(field(), 'america');
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(chosen, ['America/Sao_Paulo']);
      expect(byId('select.time-zone.list'), findsNothing);
      expect(hasRing(tester, byId('select.time-zone')), isTrue);
    });

    testWidgets('Escape empties the field, then closes; a new opening starts empty', (tester) async {
      await open(tester);
      await tester.enterText(field(), 'sao');
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(byId('select.time-zone.Europe/Paris'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(byId('field.time-zone.search'), findsNothing);
      expect(hasRing(tester, byId('select.time-zone')), isTrue);
      expect(chosen, isEmpty);
    });

    testWidgets('a press on an option of the narrowed list chooses it', (tester) async {
      await open(tester);
      await tester.enterText(field(), 'sao');
      await tester.pumpAndSettle();
      await tester.tap(byId('select.time-zone.America/Sao_Paulo'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(chosen, ['America/Sao_Paulo']);
    });
  });

  testWidgets('the choice that opens in the place of a clicked key shows the ring', (tester) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    var open = false;
    await pumpDesign(
      tester,
      StatefulBuilder(
        builder: (context, setState) => open
            ? TimeZonePicker(
                label: 'Time zone',
                zones: const ['Europe/Paris'],
                value: 'Europe/Paris',
                focusNode: node,
                searchLabel: 'Search time zones',
                noMatch: 'No time zone matches.',
                matches: (name, typed) => name.toLowerCase().contains(typed.toLowerCase()),
                onChanged: (_) {},
              )
            : ArcadeButton(
                id: 'change',
                label: 'Change',
                onPressed: () {
                  setState(() => open = true);
                  WidgetsBinding.instance.addPostFrameCallback((_) => node.requestFocus());
                },
              ),
      ),
    );
    await tester.tap(byId('button.change'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(hasRing(tester, byId('select.time-zone')), isTrue);
  });
}
