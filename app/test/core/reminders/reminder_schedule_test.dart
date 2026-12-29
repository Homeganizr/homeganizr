import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/reminders/reminder.dart';
import 'package:homeganizr/core/reminders/reminder_plan.dart';
import 'package:homeganizr/core/reminders/reminder_schedule.dart';

import 'support.dart';

final _start = DateTime.utc(2026, 12, 2, 6);

Reminder _one(String subject, {int hours = 1, ReminderKind kind = ReminderKind.task, String? title}) => Reminder(
  id: Reminder.idOf(kind, subject),
  at: _start.add(Duration(hours: hours)),
  channel: 'channel',
  title: title ?? subject,
  body: 'body',
  opens: '/now',
);

ReminderPlan _plan(List<Reminder> reminders, {Set<ReminderKind>? kinds}) =>
    ReminderPlan(kinds: kinds ?? ReminderKind.values.toSet(), reminders: reminders);

void main() {
  late FakeDevice device;
  late DateTime now;
  late ReminderSchedule schedule;
  setUp(() {
    device = FakeDevice();
    now = _start;
    schedule = ReminderSchedule(device, () => now);
  });

  test('an id fits in 32 bits and tells its kind', () {
    for (final kind in ReminderKind.values) {
      final id = Reminder.idOf(kind, '018f2b1c-7e0a-7c3e-9d5f-0123456789ab 2026-12-02');
      expect(id, inInclusiveRange(0, 0x7fffffff));
      expect(Reminder.kindOf(id), kind);
    }
    expect(Reminder.kindOf(0x7fffffff), isNull);
  });

  test('the nearest 60 are planned, of the 64 that iOS keeps', () async {
    final all = [for (var i = 100; i > 0; i--) _one('$i', hours: i)];
    await schedule.put(_plan(all));
    expect(device.titles, [for (var i = 1; i <= 60; i++) '$i']);
    now = _start.add(const Duration(hours: 10));
    device.arrive(now);
    await schedule.put(_plan(all));
    expect(device.titles.toSet(), {for (var i = 11; i <= 70; i++) '$i'});
  });

  test('what waits of a kind that was not read counts too', () async {
    await schedule.put(_plan([for (var i = 1; i <= 7; i++) _one('$i', kind: ReminderKind.things)]));
    await schedule.put(_plan([for (var i = 1; i <= 100; i++) _one('$i', hours: i)], kinds: {ReminderKind.task}));
    expect(device.scheduled, hasLength(ReminderSchedule.most));
    expect(device.scheduled.values.where((one) => one.kind == ReminderKind.things), hasLength(7));
  });

  test('the same plan again changes nothing', () async {
    await schedule.put(_plan([_one('a'), _one('b')]));
    await schedule.put(_plan([_one('b'), _one('a')]));
    expect(device.log, ['schedule', 'schedule']);
  });

  test('what is gone is taken back, and what has changed is replaced', () async {
    await schedule.put(_plan([_one('done'), _one('moved'), _one('renamed')]));
    await schedule.put(_plan([_one('moved', hours: 5), _one('renamed', title: 'New')]));
    expect(
      {for (final one in device.scheduled.values) one.title: one.at},
      {'moved': _start.add(const Duration(hours: 5)), 'New': _start.add(const Duration(hours: 1))},
    );
  });

  test('a time that has passed is not said, and nothing is said twice', () async {
    await schedule.put(_plan([_one('past', hours: -1), _one('present', hours: 0), _one('a')]));
    expect(device.titles, ['a']);
    now = _start.add(const Duration(hours: 2));
    device.arrive(now);
    // Moved to later the same day after it was said.
    await schedule.put(_plan([_one('a', hours: 6)]));
    expect(device.scheduled, isEmpty);
    // Also by an app that was started again meanwhile.
    await ReminderSchedule(device, () => now).put(_plan([_one('a', hours: 6)]));
    expect(device.scheduled, isEmpty);
    expect(device.visible, hasLength(1));
  });

  test('one that the system shows late is left alone, unless it is gone from the plan', () async {
    await schedule.put(_plan([_one('a'), _one('done')]));
    now = _start.add(const Duration(hours: 1, minutes: 3));
    await schedule.put(_plan([_one('a')]));
    expect(device.titles, ['a']);
    // Moved before it was shown: it was not said yet.
    await schedule.put(_plan([_one('a', hours: 6)]));
    expect(device.scheduled.values.single.at, _start.add(const Duration(hours: 6)));
  });

  test('one that the limit left out was not said', () async {
    final all = [for (var i = 1; i <= 61; i++) _one('$i', hours: i)];
    await schedule.put(_plan(all));
    now = _start.add(const Duration(hours: 61, minutes: 1));
    device.arrive(now);
    await schedule.put(_plan([_one('61', hours: 70)]));
    expect(device.titles, ['61']);
  });

  test('a time that comes while the plan is put in place does not stop the others', () async {
    device.onSchedule = () => now = _start.add(const Duration(hours: 2));
    await schedule.put(_plan([_one('a'), _one('b', hours: 2), _one('c', hours: 3)]));
    expect(device.titles, ['a', 'c']);
  });

  test('one that is shown goes away with its task, and stays otherwise', () async {
    await schedule.put(_plan([_one('done'), _one('open')]));
    now = _start.add(const Duration(hours: 2));
    device.arrive(now);
    await schedule.put(_plan([_one('open')]));
    expect([for (final one in device.visible.values) one.title], ['open']);
    await schedule.put(_plan(const [], kinds: const {}));
    expect(device.visible, hasLength(1));
  });

  test('of several plans at once the last one counts', () async {
    device.slow = Completer();
    final first = schedule.put(_plan([_one('first')]));
    final second = schedule.put(_plan([_one('second')]));
    final third = schedule.put(_plan([_one('third')]));
    device.slow!.complete();
    await Future.wait([first, second, third]);
    expect(device.titles, ['third']);
  });

  test('taking everything back is never left out, whatever follows', () async {
    await schedule.put(_plan([_one('a'), _one('b')], kinds: {ReminderKind.task}));
    now = _start.add(const Duration(hours: 1));
    device
      ..arrive(now)
      ..slow = Completer();
    final last = schedule.put(_plan([_one('late', hours: 9)]));
    final cleared = schedule.clear();
    final next = schedule.put(_plan(const [], kinds: const {}));
    device.slow!.complete();
    await Future.wait([last, cleared, next]);
    expect(device.scheduled, isEmpty);
    expect(device.visible, isEmpty);
    expect(device.log, contains('clear'));
  });

  test('a note that cannot be read counts as none', () async {
    for (final broken in ['', '[]', '{"a":1}', '{"1":"b"}']) {
      device
        ..kept = broken
        ..scheduled.clear();
      await schedule.put(_plan([_one('a')]));
      expect(device.titles, ['a'], reason: broken);
    }
  });
}
