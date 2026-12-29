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

/// What the two lists hold, with a notification at [hour] of today and of the six days after it.
ReminderPlan _found({
  Set<String> low = const {},
  Set<String> expiring = const {},
  bool more = false,
  int hour = 8,
  List<Reminder> others = const [],
  required DateTime readAt,
  DateTime? today,
}) {
  final first = today ?? DateTime.utc(2026, 12, 2);
  return ReminderPlan(
    kinds: ReminderKind.values.toSet(),
    reminders: others,
    things: FoundThings(
      low: low,
      expiring: expiring,
      moreLow: more,
      readAt: readAt,
      remindersFor: ({required low, required expiring}) => [
        for (var day = 0; day < 7; day++)
          Reminder(
            id: Reminder.idOf(ReminderKind.things, '${first.add(Duration(days: day))}'),
            at: first.add(Duration(days: day, hours: hour)),
            channel: 'channel',
            title: 'things',
            body: [if (low) 'low', if (expiring) 'expiring'].join(' '),
            opens: '/things',
          ),
      ],
    ),
  );
}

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
    final cleared = schedule.clear(forget: true);
    final next = schedule.put(_plan(const [], kinds: const {}));
    device.slow!.complete();
    await Future.wait([last, cleared, next]);
    expect(device.scheduled, isEmpty);
    expect(device.visible, isEmpty);
    expect(device.log, contains('clear'));
  });

  test('a note that cannot be read counts as none', () async {
    for (final broken in [
      '',
      '[]',
      '{"a":1}',
      '{"sent":{"1":"b"},"read_at":null,"told":[],"next":null}',
      '{"sent":{},"read_at":null,"told":[1],"next":null}',
    ]) {
      device
        ..kept = broken
        ..scheduled.clear();
      await schedule.put(_plan([_one('a')]));
      expect(device.titles, ['a'], reason: broken);
    }
  });

  group('things to look at', () {
    /// Day of December and hour of what waits, with the lists that it names.
    List<(int, int, String)> waits() => [
      for (final one in device.scheduled.values) (one.at.day, one.at.hour, one.body),
    ];

    void goTo(int day, [int hour = 9, int minute = 0]) {
      now = DateTime.utc(2026, 12, day, hour, minute);
      device.arrive(now);
    }

    Future<void> read({
      Set<String> low = const {},
      Set<String> expiring = const {},
      bool more = false,
      int hour = 8,
      DateTime? readAt,
    }) => schedule.put(
      _found(
        low: low,
        expiring: expiring,
        more: more,
        readAt: readAt ?? now,
        hour: hour,
        today: DateTime.utc(now.year, now.month, now.day),
      ),
    );

    test('come once the first time, however often the lists are read', () async {
      await read();
      expect(waits(), isEmpty);
      await read(low: {'bulbs'});
      await read(low: {'bulbs'});
      expect(waits(), [(2, 8, 'low')]);
      expect(device.log, ['schedule']);
      for (var day = 2; day < 12; day++) {
        goTo(day);
        await read(low: {'bulbs'});
        expect(waits(), isEmpty, reason: '$day');
      }
      expect(device.visible, hasLength(1));
    });

    test('come again when something new is on a list, and name that list alone', () async {
      await read(low: {'bulbs'});
      goTo(2);
      await read(low: {'bulbs'}, expiring: {'milk'});
      expect(waits(), [(3, 8, 'expiring')]);
      goTo(3);
      await read(low: {'bulbs', 'soap'}, expiring: {'milk', 'eggs'});
      expect(waits(), [(4, 8, 'low expiring')]);
      // The one before stays until the new one is there.
      expect([for (final one in device.visible.values) one.at.day], [3]);
      goTo(4);
      await read(low: {'bulbs', 'soap'}, expiring: {'milk', 'eggs'});
      expect(waits(), isEmpty);
      expect([for (final one in device.visible.values) one.at.day], [4]);
    });

    test('come again for one that left and came back', () async {
      await read(low: {'bulbs', 'soap'});
      goTo(2);
      await read(low: {'bulbs', 'soap'});
      await read(low: {'soap'});
      expect(waits(), isEmpty);
      await read(low: {'bulbs', 'soap'});
      expect(waits(), [(3, 8, 'low')]);
    });

    test('do not come for one that leaves before the hour', () async {
      await read(low: {'bulbs'});
      await read();
      expect(waits(), isEmpty);
      await read(low: {'bulbs'});
      goTo(2);
      expect(device.visible, hasLength(1));
      await read();
      expect(device.visible, isEmpty);
    });

    test('count each list on its own', () async {
      await read(expiring: {'milk'});
      goTo(2);
      await read(expiring: {'milk'}, low: {'milk'});
      expect(waits(), [(3, 8, 'low')]);
      goTo(3);
      await read(expiring: {'milk'});
      await read(expiring: {'milk'}, low: {'milk'});
      expect(waits(), [(4, 8, 'low')]);
    });

    test('are left alone by an older read, unless the clock was put back', () async {
      final old = now;
      await read(low: {'bulbs'});
      now = DateTime.utc(2026, 12, 2, 7);
      // The refresh in the background.
      await ReminderSchedule(device, () => now).put(_found(low: {'bulbs', 'soap'}, readAt: now));
      await read(low: {'bulbs'}, readAt: old);
      expect(waits(), [(2, 8, 'low')]);
      goTo(2);
      await read(low: {'bulbs'}, readAt: old);
      expect(device.visible, hasLength(1));
      await read(low: {'bulbs', 'soap'});
      expect(waits(), isEmpty);
      now = DateTime.utc(2026, 12, 1, 9);
      await read(low: {'bulbs', 'new'});
      expect(waits(), isNotEmpty);
    });

    test('that the system shows late are left alone, also when something new is there already', () async {
      await read(low: {'bulbs'});
      now = DateTime.utc(2026, 12, 2, 8, 3);
      await read(low: {'bulbs'}, hour: 20);
      expect(waits(), [(2, 8, 'low')]);
      await read(low: {'bulbs', 'soap'});
      expect(waits(), [(2, 8, 'low'), (3, 8, 'low')]);
    });

    test('move with the hour before it, and stay quiet after it', () async {
      await read(low: {'bulbs'});
      await read(low: {'bulbs'}, hour: 20);
      expect(waits(), [(2, 20, 'low')]);
      await read(low: {'bulbs'}, hour: 5);
      expect(waits(), [(3, 5, 'low')]);
      goTo(3);
      await read(low: {'bulbs'}, hour: 20);
      expect(waits(), isEmpty);
      // At most one on a day.
      await read(low: {'bulbs', 'soap'}, hour: 20);
      expect(waits(), [(4, 20, 'low')]);
    });

    test('were not said while the device may not notify, or when the limit left them out', () async {
      await read(low: {'bulbs'});
      device.allowed = false;
      goTo(2);
      await read(low: {'bulbs'});
      expect(waits(), [(3, 8, 'low')]);

      final many = [for (var i = 1; i <= 60; i++) _one('$i', hours: 5)];
      await schedule.put(_found(low: {'bulbs'}, others: many, readAt: now));
      expect(waits().where((one) => one.$3 == 'low'), isEmpty);
      device.allowed = true;
      goTo(4);
      await read(low: {'bulbs'});
      expect(waits(), [(5, 8, 'low')]);
    });

    test('of a list that is longer than the answer are not forgotten', () async {
      await read(low: {'bulbs', 'soap'}, more: true);
      goTo(2);
      await read(low: {'soap'}, more: true);
      await read(low: {'bulbs', 'soap'}, more: true);
      expect(waits(), isEmpty);
    });

    test('stay known while the lists are not read, and are forgotten with the switch', () async {
      await read(low: {'bulbs'});
      goTo(2);
      await schedule.put(_plan(const [], kinds: const {ReminderKind.task}));
      await ReminderSchedule(device, () => now).put(_found(low: {'bulbs'}, readAt: now));
      expect(waits(), isEmpty);
      await schedule.put(_plan(const []));
      expect(device.kept, isNot(contains('bulbs')));
      await read(low: {'bulbs'});
      expect(waits(), [(3, 8, 'low')]);
    });

    test('are forgotten when everything is taken back, or stay known for the same member', () async {
      await read(low: {'bulbs'});
      await schedule.clear(forget: false);
      expect(device.kept, isNull, reason: 'nothing was said yet');
      await read(low: {'bulbs'});
      goTo(2);
      await schedule.clear(forget: false);
      expect(device.visible, isEmpty);
      await read(low: {'bulbs'});
      expect(waits(), isEmpty);
      await schedule.clear(forget: true);
      expect(device.kept, isNull);
      await read(low: {'bulbs'});
      expect(waits(), [(3, 8, 'low')]);
    });
  });
}
