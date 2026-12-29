import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/reminders/reminder_choices.dart';
import 'package:homeganizr/core/reminders/reminders.dart';

import '../../core/reminders/support.dart';
import '../support.dart';
import '../tasks/entries.dart' show now, upcoming;
import '../things/items/entries.dart' as items;
import 'frame_entries.dart';

void main() {
  setUpAll(loadFonts);

  late FakeDevice device;
  void panelTest(String name, Future<void> Function(Core core) body, {Size size = phone}) => screenTest(
    name,
    (core) async {
      core.server.handlers['GET /api/v1/now'] = (_) => json(200, now());
      core.server.handlers['GET /api/v1/upcoming'] = (_) => json(200, upcoming(const {}));
      core.server.handlers['GET /api/v1/low-items'] = (_) => json(200, items.low([]));
      core.server.handlers['GET /api/v1/expiring-items'] = (_) => json(200, items.expiring([]));
      await body(core);
    },
    size: size,
    overrides: [zoneOffsetOverride(const Duration(hours: 1)), reminderDeviceProvider.overrideWith((_) => device)],
  );
  setUp(() => device = FakeDevice()..allowed = false);

  Future<void> press(Core core, String id, {int times = 1}) async {
    await core.tester.ensureVisible(byId(id));
    await core.tester.pump();
    for (var i = 0; i < times; i++) {
      await core.tester.tap(byId(id));
    }
    await core.wait();
  }

  bool isOn(Core core, String kind) =>
      core.tester.getSemantics(byId('toggle.reminders.$kind')).flagsCollection.isToggled == Tristate.isTrue;
  ReminderChoices choices(Core core) => core.container.read(reminderSettingsProvider);
  final refusal = find.textContaining('does not let Homeganizr notify you');

  panelTest('three switches, all off, and the system is not asked at the start', (core) async {
    await openApp(core, '/house', me: me());
    for (final kind in ['tasks', 'morning', 'things']) {
      expect(isOn(core, kind), isFalse, reason: kind);
    }
    expect(byId('select.reminders.hour'), findsNothing);
    expect(byId('choice.reminders.whose.mine'), findsNothing);
    expect(refusal, findsNothing);
    expect(find.textContaining('up to 7 days ahead'), findsOneWidget);
    expect(device.asked, 0);
  });

  panelTest('the first switch asks, and shows what belongs to it', (core) async {
    await openApp(core, '/house', me: me());
    await press(core, 'toggle.reminders.tasks', times: 2);
    expect(device.asked, 1);
    expect(isOn(core, 'tasks'), isTrue);
    expect(byId('select.reminders.hour'), findsNothing);
    await press(core, 'choice.reminders.whose.mine');
    await press(core, 'toggle.reminders.morning');
    expect(device.asked, 1);
    expect(byId('select.reminders.hour'), findsOneWidget);
    expect(find.text('8:00 AM'), findsWidgets);
    expect(choices(core), const ReminderChoices(tasks: true, morning: true, whose: ReminderWhose.mine));

    await press(core, 'toggle.reminders.tasks');
    await press(core, 'toggle.reminders.morning');
    await press(core, 'toggle.reminders.things');
    expect(byId('select.reminders.hour'), findsOneWidget);
    expect(byId('choice.reminders.whose.mine'), findsNothing);
  });

  panelTest('a refusal leaves the switch off and says where to allow it', (core) async {
    device.answer = false;
    await openApp(core, '/house', me: me());
    await press(core, 'toggle.reminders.tasks');
    expect(isOn(core, 'tasks'), isFalse);
    expect(choices(core), const ReminderChoices());
    expect(refusal, findsOneWidget);

    // The member allows it in the system's settings and comes back.
    device.allowed = true;
    core.tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await core.wait();
    expect(refusal, findsNothing);
    await press(core, 'toggle.reminders.tasks');
    expect(isOn(core, 'tasks'), isTrue);
    expect(device.asked, 1);
  });

  panelTest('a permission that is taken away later is said, and the switch can go off', (core) async {
    device.allowed = true;
    await openApp(core, '/house', me: me());
    await press(core, 'toggle.reminders.tasks');
    expect(refusal, findsNothing);
    device.allowed = false;
    core.tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await core.wait();
    expect(refusal, findsOneWidget);
    expect(isOn(core, 'tasks'), isTrue);
    await press(core, 'toggle.reminders.tasks');
    expect(isOn(core, 'tasks'), isFalse);
    expect(refusal, findsNothing);
    expect(device.asked, 0);
  });

  for (final (language, title) in [('en', 'Notifications'), ('fr', 'Notifications'), ('es', 'Notificaciones')]) {
    panelTest('it fits a small phone with large letters ($language)', (core) async {
      core.tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(core.tester.platformDispatcher.clearTextScaleFactorTestValue);
      device.answer = false;
      await openApp(core, '/house', me: me(language: language));
      expect(find.text(title), findsOneWidget);
      await press(core, 'toggle.reminders.things');
      device.answer = true;
      await press(core, 'toggle.reminders.things');
      await press(core, 'toggle.reminders.morning');
      expect(byId('choice.reminders.whose.mineAndNobodys'), findsOneWidget);
    }, size: const Size(320, 700));
  }

  screenTest('a browser has no such setting', (core) async {
    await openApp(core, '/house', me: me());
    expect(byId('section.time-format'), findsOneWidget);
    expect(byId('section.notifications'), findsNothing);
    expect(byId('toggle.reminders.tasks'), findsNothing);
  });
}
