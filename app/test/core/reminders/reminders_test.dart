import 'package:flutter/widgets.dart' show AppLifecycleState, SizedBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/reminders/background_refresh.dart';
import 'package:homeganizr/core/reminders/reminder.dart';
import 'package:homeganizr/core/reminders/reminder_choices.dart';
import 'package:homeganizr/core/reminders/reminders.dart';
import 'package:homeganizr/core/routing/router.dart';
import 'package:homeganizr/core/server/server_record.dart';
import 'package:homeganizr/core/session/session.dart';

import '../../features/demo.dart' show health, healthOf;
import '../../features/support.dart' show addressOf, openApp;
import '../../features/tasks/entries.dart' hide member;
import '../../features/things/items/entries.dart' as items;
import '../server/fake_vault.dart';
import '../support.dart';
import 'support.dart';

const _now = 'GET /api/v1/now';
const _upcoming = 'GET /api/v1/upcoming';
const _expiring = 'GET /api/v1/expiring-items';
const _low = 'GET /api/v1/low-items';
const _signOut = 'DELETE /api/v1/session';

late FakeDevice _device;
late ServerRecord _record;

/// A phone at 07:00 of Wednesday 2 December, one hour ahead of UTC.
void _phoneTest(String name, Future<void> Function(Core core) body, {ReminderDevice? Function()? device}) {
  _device = FakeDevice();
  coreTest(
    name,
    (core) async {
      core.sleep(DateTime.utc(2026, 12, 2, 6).difference(core.time.now()));
      _serve(core, [entry('Bins', time: '20:00')]);
      core.server.handlers[_expiring] = (_) => json(200, items.expiring([], today: '2026-12-02'));
      core.server.handlers[_low] = (_) => json(200, items.low([items.located('Bulbs')]));
      core.server.handlers[_signOut] = (_) => noContent();
      await body(core);
      await core.tester.pumpWidget(const SizedBox());
      await core.wait();
    },
    overrides: [
      zoneOffsetOverride(const Duration(hours: 1)),
      // Made anew for each test, once it runs.
      reminderDeviceProvider.overrideWith((_) => device == null ? _device = FakeDevice() : device()),
    ],
    record: () => _record = ServerRecord(FakeVault())..moveTo(homeOrigin),
  );
}

void _serve(Core core, List<Object?> dueToday) {
  core.server.handlers[_now] = (_) => json(200, now(dueToday: dueToday));
  core.server.handlers[_upcoming] = (_) => json(200, upcoming(const {}));
}

ReminderChoices _choices(Core core) => core.container.read(reminderSettingsProvider);

Future<void> _choose(Core core, ReminderChoices choices) async {
  core.container.read(reminderSettingsProvider.notifier).change(choices);
  await core.wait();
}

const _tasksOn = ReminderChoices(tasks: true);

void main() {
  /// Signed in, with the notifications of the tasks.
  Future<void> open(Core core, {ReminderChoices choices = _tasksOn, Map<String, Object?>? me}) async {
    await openApp(core, '/house', me: me ?? member());
    await _choose(core, choices);
  }

  _phoneTest('with everything off, nothing is read and nothing is planned', (core) async {
    await openApp(core, '/house', me: member());
    expect(core.server.requests, isNot(contains(_upcoming)));
    expect(core.server.requests, isNot(contains(_low)));
    expect(_device.scheduled, isEmpty);
    expect(_device.asked, 0);
    expect(_device.log, isNot(contains('refresh on')));
  });

  _phoneTest('a switch reads what it needs alone, and off again takes its notifications back', (core) async {
    await open(core);
    expect(_device.titles, ['Bins']);
    expect(_device.log, contains('refresh on'));
    expect(core.server.requests, isNot(contains(_low)));
    await _choose(core, const ReminderChoices(things: true));
    expect(_device.titles, ['Things to look at']);
    await _choose(core, const ReminderChoices());
    expect(_device.scheduled, isEmpty);
  });

  _phoneTest('the device keeps when the app was last in front, for the refresh in the background', (core) async {
    await openApp(core, '/house', me: member());
    expect(core.storage.values, isNot(contains(KeptReminders.seenKey)));
    await _choose(core, _tasksOn);
    core.sleep(const Duration(hours: 1));
    core.tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    expect(core.storage.values[KeptReminders.seenKey], '${core.time.now().millisecondsSinceEpoch}');
    core.tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await core.wait();
  });

  _phoneTest('a change that the server tells is planned at once', (core) async {
    await open(core);
    _serve(core, [entry('Bins', time: '21:00'), entry('Plants', time: '10:00')]);
    core.socket.say('tasks.changed');
    await core.wait(const Duration(seconds: 1));
    expect(_device.titles.toSet(), {'Bins', 'Plants'});
    // Done, deleted, discarded or paused: it is on no list any more.
    _serve(core, []);
    core.socket.say('tasks.changed');
    await core.wait(const Duration(seconds: 1));
    expect(_device.scheduled, isEmpty);
  });

  _phoneTest('an answer about the tasks alone does not bring back the lists from before a background refresh', (
    core,
  ) async {
    await open(core, choices: const ReminderChoices(tasks: true, things: true));
    // The refresh in the background finds something new and the notification comes, while the app sleeps.
    core.sleep(const Duration(minutes: 30));
    core.server.handlers[_low] = (_) => json(200, items.low([items.located('Bulbs'), items.located('Soap')]));
    core.server.handlers[health] = (_) => json(200, healthOf(null));
    final refresh = BackgroundRefresh(
      core.container,
      _device,
      keptNow: () async => core.storage.values[KeptReminders.key],
      seenNow: () async => core.storage.values[KeptReminders.seenKey],
    );
    await core.done(refresh.run());
    core.sleep(const Duration(hours: 2));
    _device.arrive(core.time.now());
    expect(_device.visible, hasLength(1));
    // Back in front: the tasks answer first.
    final lists = Held();
    core.server.handlers[_low] = lists.call;
    _serve(core, [entry('Bins', time: '21:00')]);
    core.socket
      ..say('tasks.changed')
      ..say('items.changed');
    await core.wait(const Duration(seconds: 1));
    expect(_device.scheduled.values.single.at, DateTime.utc(2026, 12, 2, 20));
    lists.answer(json(200, items.low([items.located('Bulbs'), items.located('Soap')])));
    await core.wait();
    expect(_device.titles, ['Bins']);
    expect(_device.visible, hasLength(1));
  });

  _phoneTest('a server that does not answer leaves what was planned', (core) async {
    await open(core);
    core.server.handlers.remove(_now);
    core.socket.say('tasks.changed');
    await core.wait(const Duration(seconds: 1));
    expect(_device.titles, ['Bins']);
  });

  _phoneTest('the texts follow the language and the time format', (core) async {
    await open(core, choices: const ReminderChoices(tasks: true, daily: true));
    expect(_device.scheduled.values.map((one) => one.body), containsAll(['8:00 PM', 'Bins']));
    core.socket.say('me.updated', {'me': member(version: 2, language: 'fr', timeFormat: 'h24')});
    await core.wait();
    expect(_device.scheduled.values.map((one) => one.body), containsAll(['20:00', 'Bins']));
    expect(_device.titles, contains("1 tâche pour aujourd'hui"));
  });

  group('nothing of a member stays', () {
    _phoneTest('after a sign-out: neither what waits, nor what is shown, nor the choices', (core) async {
      await open(core, choices: const ReminderChoices(tasks: true, things: true));
      _device.arrive(DateTime.utc(2026, 12, 2, 7));
      expect(_device.scheduled, isNotEmpty);
      expect(_device.visible, isNotEmpty);
      await core.done(core.session.signOut());
      await core.wait();
      expect(core.state, isA<SignedOut>());
      expect(_device.scheduled, isEmpty);
      expect(_device.visible, isEmpty);
      expect(_device.kept, isNull);
      expect(core.storage.values.keys, isNot(contains(startsWith(KeptReminders.key))));
      // A refresh that runs has to see it and to take back what it plans. So nothing stops it here.
      expect(_device.log, isNot(contains('refresh off')));
    });

    _phoneTest('when the session has ended by itself; the choices wait for the same member', (core) async {
      await open(core);
      core.server.handlers['GET /api/v1/me'] = (_) => notSignedIn();
      await core.done(core.session.refresh());
      await core.wait();
      expect(core.state, isA<SignedOut>());
      expect(_device.scheduled, isEmpty);
      expect(KeptReminders.read(core.storage.values[KeptReminders.key])!.signedIn, isFalse);

      core.server.handlers['POST /api/v1/session'] = (_) => json(200, member());
      core.server.handlers['GET /api/v1/me'] = (_) => json(200, member());
      await core.done(core.session.signIn(email: 'a', password: 'b'));
      await core.wait();
      expect(_choices(core), _tasksOn);
      expect(_device.titles, ['Bins']);
      expect(KeptReminders.read(core.storage.values[KeptReminders.key])!.signedIn, isTrue);
    });

    _phoneTest('but the same member is not told of the same things again after such an end', (core) async {
      await open(core, choices: const ReminderChoices(things: true));
      core.sleep(const Duration(hours: 2));
      _device.arrive(core.time.now());
      expect(_device.visible, hasLength(1));
      core.server.handlers['GET /api/v1/me'] = (_) => notSignedIn();
      await core.done(core.session.refresh());
      await core.wait();
      expect(_device.visible, isEmpty);
      core.server.handlers['POST /api/v1/session'] = (_) => json(200, member());
      core.server.handlers['GET /api/v1/me'] = (_) => json(200, member());
      await core.done(core.session.signIn(email: 'a', password: 'b'));
      await core.wait();
      expect(_device.scheduled, isEmpty);

      // Another member starts anew.
      core.server.handlers['GET /api/v1/me'] = (_) => json(200, member(id: 'noor'));
      await core.done(core.session.refresh());
      await core.wait();
      expect(_device.kept, isNot(contains('Bulbs')));
      await _choose(core, const ReminderChoices(things: true));
      expect(_device.titles, ['Things to look at']);
    });

    _phoneTest('when another member is signed in after it', (core) async {
      await open(core);
      core.server.handlers['GET /api/v1/me'] = (_) => json(200, member(id: 'noor'));
      await core.done(core.session.refresh());
      await core.wait();
      expect(core.state.me!.member.id, 'noor');
      expect(_device.scheduled, isEmpty);
      expect(_choices(core), const ReminderChoices());
      expect(core.storage.values, isNot(contains(KeptReminders.key)));
    });

    _phoneTest('when the phone goes to another server', (core) async {
      await open(core);
      core.server.handlers['GET /api/v1/me'] = Held().call;
      _record.moveTo('https://other.example.test');
      await core.wait();
      expect(_device.scheduled, isEmpty);
      expect(core.storage.values, isNot(contains(KeptReminders.key)));
    });
  });

  _phoneTest('a server out of reach at the start keeps the notifications and the choices', (core) async {
    core.storage.write(
      KeptReminders.key,
      const KeptReminders(server: homeOrigin, member: 'sam', choices: _tasksOn).write(),
    );
    core.server.handlers['GET /api/v1/me'] = (_) => json(503, {'code': 'unavailable', 'message': 'Later.'});
    await openApp(core, '/now');
    expect(core.state, isA<SessionUnknown>());
    expect(_device.log, isNot(contains('clear')));
    core.server.handlers['GET /api/v1/me'] = (_) => json(200, member());
    await core.done(core.session.refresh());
    await core.wait();
    expect(_device.titles, ['Bins']);
  });

  group('a tap', () {
    _phoneTest('opens what the notification is about', (core) async {
      core.server.handlers['GET /api/v1/tasks/t-Bins'] = (_) => json(200, task('Bins'));
      await open(core);
      for (final address in ['/now', '/things', '/tasks/t-Bins']) {
        _device.tap!(address);
        await core.wait();
        expect(addressOf(core.container.read(routerProvider)), address);
      }
    });

    _phoneTest('leads through the sign-in when nobody is signed in', (core) async {
      await openApp(core, '/now');
      _device.tap!('/things');
      await core.wait();
      final router = core.container.read(routerProvider);
      expect(addressOf(router), startsWith('/signin'));
      core.server.handlers['POST /api/v1/session'] = (_) => json(200, member());
      core.server.handlers['GET /api/v1/me'] = (_) => json(200, member());
      await core.done(core.session.signIn(email: 'a', password: 'b'));
      await core.wait();
      expect(addressOf(router), '/things');
    });

    _phoneTest('goes to no address outside the app', (core) async {
      await openApp(core, '/house', me: member());
      _device.tap!('https://elsewhere.example');
      await core.wait();
      expect(addressOf(core.container.read(routerProvider)), '/now');
    });
  });

  _phoneTest('a browser reads nothing for notifications, whatever is stored', (core) async {
    core.storage.write(
      KeptReminders.key,
      const KeptReminders(server: homeOrigin, member: 'sam', choices: _tasksOn).write(),
    );
    await openApp(core, '/house', me: member());
    expect(core.server.requests, isNot(contains(_upcoming)));
  }, device: () => null);
}
