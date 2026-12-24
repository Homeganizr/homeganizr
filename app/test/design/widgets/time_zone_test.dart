import 'package:flutter_test/flutter_test.dart';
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
        onChanged: (value) => chosen = value,
      ),
    );
    await tester.tap(byId('select.time-zone'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Europe/Kiev').last);
    await tester.pumpAndSettle();
    expect(chosen, 'Europe/Kyiv');
  });
}
