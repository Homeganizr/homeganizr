import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/reminders/background_refresh.dart';
import 'package:homeganizr/core/reminders/reminder.dart';
import 'package:homeganizr/core/reminders/reminder_choices.dart';
import 'package:homeganizr/core/reminders/reminder_note.dart';

import '../../features/demo.dart' show health, healthOf;
import '../../features/tasks/entries.dart' hide member;
import '../support.dart';
import 'support.dart';

const _me = 'GET /api/v1/me';
const _now = 'GET /api/v1/now';

String _kept({String server = homeOrigin, String member = 'sam', bool signedIn = true, bool tasks = true}) =>
    KeptReminders(
      server: server,
      member: member,
      signedIn: signedIn,
      choices: ReminderChoices(tasks: tasks),
    ).write();

void main() {
  late FakeDevice device;

  /// What the disk holds.
  String? disk;
  DateTime? seen;
  late BackgroundRefresh work;

  /// A phone where "Old" waits since the last read.
  void refreshTest(String name, Future<void> Function(Core core, Future<void> Function() refresh) body) =>
      coreTest(name, (core) async {
        core.sleep(DateTime.utc(2026, 12, 2, 6).difference(core.time.now()));
        device = FakeDevice();
        disk = _kept();
        seen = core.time.now();
        await device.schedule(
          Reminder(
            id: Reminder.idOf(ReminderKind.task, 'Old'),
            at: DateTime.utc(2026, 12, 2, 10),
            channel: '',
            title: 'Old',
            body: '',
            opens: '/now',
          ),
        );
        core.server.handlers[health] = (_) => json(200, healthOf(null));
        core.server.handlers[_me] = (_) => json(200, member());
        core.server.handlers[_now] = (_) => json(200, now(dueToday: [entry('Bins', time: '20:00')]));
        core.server.handlers['GET /api/v1/upcoming'] = (_) => json(200, upcoming(const {}));
        work = BackgroundRefresh(
          core.container,
          device,
          keptNow: () async => disk,
          seenNow: () async => seen == null ? null : '${seen!.millisecondsSinceEpoch}',
        );
        await body(core, () => core.done(work.run()));
      }, overrides: [zoneOffsetOverride(const Duration(hours: 1))]);

  refreshTest('reads once and plans again', (core, refresh) async {
    await refresh();
    expect(device.titles, ['Bins']);
    expect(core.server.requests, [health, _me, _now, 'GET /api/v1/upcoming']);
  });

  refreshTest('without an answer, what was planned stays', (core, refresh) async {
    core.server.handlers.remove(_now);
    await refresh();
    expect(device.titles, ['Old']);
    core.server.handlers[_me] = (_) => json(503, {'code': 'unavailable', 'message': 'Later.'});
    await refresh();
    expect(device.titles, ['Old']);
  });

  for (final (name, answer) in [
    ('0.0.6', healthOf(null, version: '0.0.6')),
    // Its answer is no `Health`: the field about the app is missing.
    ('0.0.1', {'status': 'ok', 'version': '0.0.1'}),
  ]) {
    refreshTest('a server of version $name is too old: it is asked nothing else, and what was planned stays', (
      core,
      refresh,
    ) async {
      core.server.handlers[health] = (_) => json(200, answer);
      await refresh();
      expect(core.server.requests, [health]);
      expect(device.titles, ['Old']);
      // After the upgrade, the next refresh plans again.
      core.server.handlers[health] = (_) => json(200, healthOf(null, version: '0.0.7'));
      await refresh();
      expect(device.titles, ['Bins']);
    });
  }

  refreshTest('a server that does not tell its version counts as new enough', (core, refresh) async {
    core.server.handlers[health] = (_) => json(503, null);
    await refresh();
    expect(device.titles, ['Bins']);
  });

  refreshTest('a server that cannot be reached is asked once', (core, refresh) async {
    core.server.handlers.remove(health);
    await refresh();
    expect(core.server.requests, [health]);
    expect(device.titles, ['Old']);
  });

  for (final (name, kept) in [
    ('nobody chose anything', null),
    ('the session has ended', _kept(signedIn: false)),
    ('every switch is off', _kept(tasks: false)),
  ]) {
    refreshTest('when $name, it takes everything back and asks the server nothing', (core, refresh) async {
      disk = kept;
      await refresh();
      expect(device.scheduled, isEmpty);
      expect(core.server.requests, isEmpty);
      expect(device.log.last, 'refresh off');
    });
  }

  refreshTest('a session that the server ended takes everything back', (core, refresh) async {
    core.server.handlers[_me] = (_) => notSignedIn();
    await refresh();
    expect(device.scheduled, isEmpty);
  });

  refreshTest('it remembers the things it spoke of for a session that has ended, and not after a sign-out', (
    core,
    refresh,
  ) async {
    device.kept = const ReminderNote(told: {'low bulbs'}).write();
    disk = _kept(signedIn: false);
    await refresh();
    expect(ReminderNote.read(device.kept).told, {'low bulbs'});
    disk = null;
    await refresh();
    expect(device.kept, isNull);
  });

  for (final (name, kept) in [
    ('another member', _kept(member: 'noor')),
    ('another server', _kept(server: 'https://other.example.test')),
  ]) {
    refreshTest('the choices of $name lead to nothing', (core, refresh) async {
      disk = kept;
      await refresh();
      expect(device.scheduled, isEmpty);
      expect(core.server.requests, isNot(contains(_now)));
    });
  }

  refreshTest('a sign-out in the app meanwhile wins', (core, refresh) async {
    core.server.handlers[_now] = (_) {
      disk = null;
      return json(200, now(dueToday: [entry('Bins', time: '20:00')]));
    };
    await refresh();
    expect(device.scheduled, isEmpty);
  });

  refreshTest('stopped by the system before it plans, after a sign-out, it leaves nothing', (core, refresh) async {
    final held = Held();
    core.server.handlers[_now] = held.call;
    final running = work.run();
    await core.wait();
    disk = null;
    await device.cancelAll();
    await core.done(work.stop());
    held.answer(json(200, now(dueToday: [entry('Bins', time: '20:00')])));
    await core.done(running);
    expect(device.scheduled, isEmpty);
  });

  refreshTest('stopped by the system while it plans, after a sign-out, it leaves nothing', (core, refresh) async {
    core.server.handlers[_now] = (_) => json(
      200,
      now(
        dueToday: [
          entry('Bins', time: '20:00'),
          entry('Pills', time: '21:00'),
        ],
      ),
    );
    Future<void>? stopped;
    device.onSchedule = () {
      if (stopped != null) return;
      // The sign-out takes everything back between the first notification and the second.
      disk = null;
      device.scheduled.clear();
      stopped = work.stop();
    };
    unawaited(work.run());
    await core.wait();
    await core.done(stopped!);
    expect(device.scheduled, isEmpty);
  });

  refreshTest('it reads no more a week after the app was last in front, and what waits stays', (core, refresh) async {
    core.sleep(const Duration(days: 7, minutes: 1));
    await refresh();
    seen = null;
    await refresh();
    expect(core.server.requests, isEmpty);
    expect(device.titles, ['Old']);
  });

  refreshTest('a choice changed in the app meanwhile is planned', (core, refresh) async {
    core.server.handlers[_now] = (_) {
      disk = const KeptReminders(server: homeOrigin, member: 'sam', choices: ReminderChoices(daily: true)).write();
      return json(200, now(dueToday: [entry('Bins', time: '20:00')]));
    };
    await refresh();
    expect(device.titles, ['1 task for today']);
  });
}
