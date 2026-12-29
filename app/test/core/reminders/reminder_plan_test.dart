import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/api/gen/homeganizr_api.dart';
import 'package:homeganizr/core/device/device.dart';
import 'package:homeganizr/core/format/format.dart';
import 'package:homeganizr/core/household/household_clock.dart';
import 'package:homeganizr/core/l10n/l10n.dart';
import 'package:homeganizr/core/reminders/reminder.dart';
import 'package:homeganizr/core/reminders/reminder_choices.dart';
import 'package:homeganizr/core/reminders/reminder_plan.dart';

import '../../features/tasks/entries.dart' hide member;
import '../../features/tasks/entries.dart' as entries show member;
import '../../features/things/items/entries.dart' as items;
import '../support.dart' show member;
import 'support.dart';

/// Paris in December: one hour ahead.
Duration? _paris(String _, DateTime _) => const Duration(hours: 1);

/// 07:00 of the household's Wednesday 2 December.
final _seven = DateTime.utc(2026, 12, 2, 6);

ReminderPlan _plan(
  ReminderChoices choices, {
  ReminderTasks? tasks,
  ReminderThings? things,
  DateTime? now,
  String language = 'en',
  String timeFormat = 'h12',
  ZoneOffset zone = _paris,
}) => planReminders(
  choices: choices,
  me: Me.fromJson(member()),
  texts: lookupAppLocalizations(Locale(language)),
  format: Format(language, timeFormat: TimeFormat.fromJson(timeFormat)),
  clock: HouseholdClock('Europe/Paris', zone),
  now: now ?? _seven,
  tasks: tasks,
  things: things,
);

ReminderThings _things({bool low = false, bool expiring = false}) => (
  at: _seven,
  low: LowItems.fromJson(items.low([if (low) items.located('Bulbs', quantity: 1, minimum: 3)])),
  expiring: ExpiringItems.fromJson(
    items.expiring([if (expiring) items.located('Milk', expires: '2026-12-03')], today: '2026-12-02'),
  ),
);

void main() {
  const tasksOn = ReminderChoices(tasks: true);
  const dailyOn = ReminderChoices(daily: true);
  const thingsOn = ReminderChoices(things: true);
  final sam = entries.member('sam');
  final noor = entries.member('noor');

  test('nothing is on at first, so nothing is planned', () {
    final plan = _plan(
      const ReminderChoices(),
      tasks: tasksOf(dueToday: [entry('Bins', time: '20:00')]),
      things: _things(low: true, expiring: true),
    );
    expect(plan.reminders, isEmpty);
    expect(plan.kinds, ReminderKind.values.toSet());
  });

  group('a task at its time', () {
    test('has its title, its time as the member reads it and its places, and opens the task', () {
      final tasks = tasksOf(
        dueToday: [
          entry('Bins', time: '20:00', places: [place('Kitchen'), place('Garage')]),
          entry('Plants', time: '09:30'),
          entry('Sweep'),
        ],
      );
      final plan = _plan(tasksOn, tasks: tasks).reminders;
      expect([for (final one in plan) one.title], ['Bins', 'Plants']);
      expect(plan.first.body, '8:00 PM · Kitchen and Garage');
      expect(plan.first.opens, '/tasks/t-Bins');
      expect(plan.first.at, DateTime.utc(2026, 12, 2, 19));
      expect(plan.last.body, '9:30 AM');
      final french = _plan(tasksOn, tasks: tasks, language: 'fr', timeFormat: 'h24').reminders;
      expect(french.first.body, '20:00 · Kitchen et Garage');
    });

    test('is planned for today and six days more', () {
      final plan = _plan(
        tasksOn,
        tasks: tasksOf(
          days: {
            '2026-12-03': [upcomingEntry('Tomorrow', time: '08:00')],
            '2026-12-08': [upcomingEntry('Last', time: '08:00', plain: true)],
            '2026-12-09': [upcomingEntry('Beyond', time: '08:00')],
          },
        ),
      ).reminders;
      expect([for (final one in plan) one.title], ['Tomorrow', 'Last']);
    });

    test('is one notification for each day, and stays the same one when its time changes', () {
      List<int> ids(String time) => [
        for (final one in _plan(
          tasksOn,
          tasks: tasksOf(
            dueToday: [entry('Bins', time: time)],
            days: {
              '2026-12-03': [upcomingEntry('Bins', time: time)],
            },
          ),
        ).reminders)
          one.id,
      ];
      expect(ids('20:00').toSet(), hasLength(2));
      expect(ids('20:00'), ids('21:00'));
    });

    test("follows the household's zone through a clock change", () {
      // Paris, 29 March 2026: at 02:00 it is 03:00.
      Duration spring(String _, DateTime at) => Duration(hours: at.isBefore(DateTime.utc(2026, 3, 29, 1)) ? 1 : 2);
      final plan = _plan(
        tasksOn,
        zone: spring,
        now: DateTime.utc(2026, 3, 28, 6),
        tasks: tasksOf(
          today: '2026-03-28',
          dueToday: [entry('Before', time: '09:00')],
          days: {
            '2026-03-29': [upcomingEntry('Skipped', time: '02:30'), upcomingEntry('After', time: '09:00')],
          },
        ),
      ).reminders;
      expect(
        {for (final one in plan) one.title: one.at.toUtc()},
        {
          'Before': DateTime.utc(2026, 3, 28, 8),
          'Skipped': DateTime.utc(2026, 3, 29, 1),
          'After': DateTime.utc(2026, 3, 29, 7),
        },
      );
    });

    test('is not planned when the device does not know the zone', () {
      final plan = _plan(
        tasksOn,
        zone: (_, _) => null,
        tasks: tasksOf(dueToday: [entry('Bins', time: '20:00')]),
      );
      expect(plan.reminders, isEmpty);
      expect(plan.kinds, ReminderKind.values.toSet());
    });
  });

  test('what is still open from an earlier day, or has no date, is never spoken of', () {
    final plan = _plan(
      const ReminderChoices(tasks: true, daily: true),
      tasks: tasksOf(
        stillOpen: [entry('Old', date: '2026-12-01', time: '20:00')],
        anyTime: [entry('Some day')],
      ),
    );
    expect(plan.reminders, isEmpty);
  });

  test('an answer of the day before says nothing of that day', () {
    final plan = _plan(
      const ReminderChoices(tasks: true, daily: true),
      now: DateTime.utc(2026, 12, 3, 6),
      tasks: tasksOf(
        dueToday: [entry('Yesterday', time: '20:00')],
        days: {
          '2026-12-03': [upcomingEntry('Today', time: '20:00')],
        },
      ),
    ).reminders;
    expect([for (final one in plan) one.title], ['Today', '1 task for today']);
  });

  group('whose tasks', () {
    final tasks = tasksOf(
      dueToday: [
        entry('Hers', time: '20:00', assignee: noor),
        entry('His', time: '20:00', assignee: sam),
        entry('Free', time: '20:00'),
      ],
    );
    for (final (whose, expected) in [
      (ReminderWhose.mineAndNobodys, ['His', 'Free']),
      (ReminderWhose.mine, ['His']),
      (ReminderWhose.everyones, ['Hers', 'His', 'Free']),
    ]) {
      test('${whose.name}: of the tasks and of the summary', () {
        final plan = _plan(ReminderChoices(tasks: true, daily: true, whose: whose), tasks: tasks).reminders;
        expect([
          for (final one in plan)
            if (one.kind == ReminderKind.task) one.title,
        ], expected);
        final count = expected.length;
        expect(plan.last.title, '$count ${count == 1 ? 'task' : 'tasks'} for today');
      });
    }
  });

  group('the daily summary', () {
    Reminder of(List<String> titles, {String language = 'en'}) => _plan(
      dailyOn,
      language: language,
      tasks: tasksOf(dueToday: [for (final title in titles) entry(title)]),
    ).reminders.single;

    test('counts the day and names the first three', () {
      final one = of(['Bins']);
      expect((one.title, one.body, one.opens), ('1 task for today', 'Bins', '/now'));
      expect(one.at, DateTime.utc(2026, 12, 2, 7));
      expect(of(['A', 'B', 'C']).body, 'A, B, and C');
      expect(of(['A', 'B', 'C', 'D', 'E']).title, '5 tasks for today');
      expect(of(['A', 'B', 'C', 'D', 'E']).body, 'A, B, C and 2 more');
      expect(of(['A', 'B', 'C', 'D'], language: 'fr').title, "4 tâches pour aujourd'hui");
      expect(of(['A', 'B', 'C', 'D'], language: 'fr').body, 'A, B, C et 1 autre');
      expect(of(['A', 'B', 'C', 'D'], language: 'es').body, 'A, B, C y 1 más');
    });

    test('comes at the hour of the member, on the days that have something', () {
      final plan = _plan(
        dailyOn.copyWith(hour: '06:00'),
        tasks: tasksOf(
          days: {
            '2026-12-04': [upcomingEntry('Bins')],
          },
        ),
      ).reminders;
      expect(plan.single.at, DateTime.utc(2026, 12, 4, 5));
    });

    test('leaves out a time that has passed by then', () {
      final tasks = tasksOf(
        dueToday: [
          entry('Early', time: '07:30'),
          entry('Then', time: '08:00'),
          entry('Any'),
        ],
        days: {
          '2026-12-03': [upcomingEntry('Early', time: '07:30')],
        },
      );
      final plan = _plan(dailyOn, tasks: tasks).reminders;
      expect(plan.single.body, 'Then and Any');
    });
  });

  group('things to look at', () {
    test('hold identifiers alone, and tell when the server had more', () {
      final found = _plan(thingsOn, things: _things(low: true, expiring: true)).things!;
      expect((found.low.length, found.expiring.length, found.moreLow, found.moreExpiring), (1, 1, false, false));
      final more = (at: _seven, low: LowItems.fromJson(items.low([], more: true)), expiring: _things().expiring);
      expect(_plan(thingsOn, things: more).things!.moreLow, isTrue);
    });

    test('name a list and no thing, at the hour of each day', () {
      final found = _plan(thingsOn, things: _things(low: true, expiring: true)).things!;
      for (final (low, expiring, words) in [
        (true, false, '“Running low” has something in it.'),
        (false, true, '“Expiring soon” has something in it.'),
        (true, true, '“Running low” and “Expiring soon” have something in them.'),
      ]) {
        final all = found.remindersFor(low: low, expiring: expiring);
        expect(all, hasLength(plannedDays));
        expect({for (final one in all) one.id}, hasLength(plannedDays));
        expect({for (final one in all) one.at.toUtc().hour}, {7});
        expect({for (final one in all) (one.title, one.body, one.opens)}, {('Things to look at', words, '/things')});
      }
    });

    test('are left out with the switch off, or while they were not read', () {
      expect(_plan(dailyOn, things: _things(low: true)).things, isNull);
      expect(_plan(thingsOn).things, isNull);
    });
  });

  test('a kind that was not read yet is left as it is', () {
    const all = ReminderChoices(tasks: true, daily: true, things: true);
    expect(_plan(all).kinds, isEmpty);
    expect(_plan(all, tasks: tasksOf()).kinds, {ReminderKind.task, ReminderKind.daily});
    expect(_plan(all, things: _things()).kinds, {ReminderKind.things});
    expect(_plan(tasksOn).kinds, {ReminderKind.daily, ReminderKind.things});
  });

  test('no text speaks of what was not done', () {
    for (final (language, blame) in [
      ('en', 'late|overdue|missed|forg'),
      ('fr', 'retard|oubli|manqu'),
      ('es', 'atras|olvid|perdid|vencid'),
    ]) {
      final plan = _plan(
        const ReminderChoices(tasks: true, daily: true, things: true),
        language: language,
        tasks: tasksOf(
          dueToday: [for (var i = 0; i < 6; i++) entry('T$i', time: '20:00')],
          stillOpen: [entry('Old', date: '2026-12-01')],
        ),
        things: _things(low: true, expiring: true),
      );
      final things = plan.things!.remindersFor(low: true, expiring: true);
      for (final one in [...plan.reminders, ...things]) {
        expect('${one.channel} ${one.title} ${one.body}'.toLowerCase(), isNot(matches(blame)));
      }
    }
  });
}
