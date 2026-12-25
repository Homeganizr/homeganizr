import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/api/gen/homeganizr_api.dart';
import 'package:homeganizr/features/tasks/editor/task_draft.dart';

import '../entries.dart' as sent;

const today = '2026-12-02';
final blank = Draft.blank(today);
final repeating = blank.copyWith(kind: Kind.afterCompletion);
final calendar = blank.copyWith(kind: Kind.calendar);

Draft opened(Map<String, Object?> task) => Draft.of(TaskDetail.fromJson(task), today);
Map<String, Object?>? body(Draft draft, {bool? placeChosen}) => draft.input(today, placeChosen: placeChosen)?.toJson();
Object? schedule(Draft draft) => draft.schedule(today)?.toJson();

void main() {
  test('a new task leaves out what is empty, and nothing that was typed is cut or cleaned', () {
    final draft = blank.copyWith(title: '  spaced title  ', notes: '  \n ', mode: DateMode.noDate);
    expect(body(draft), {
      'title': '  spaced title  ',
      'schedule': {
        'kind': 'oneOff',
        'when': {'mode': 'noDate'},
      },
      'miss_policy': 'staysUntilHandled',
    });
    expect(body(draft.copyWith(notes: ' a\n\nb '))!['notes'], ' a\n\nb ');
    // The server refuses these: they must reach it.
    for (final notes in ['\t', ' \t ', '\u000b', '\t\n\t']) {
      expect(body(draft.copyWith(notes: notes))!['notes'], notes);
    }
  });

  test('every task opens as itself and goes back as it was', () {
    final schedules = [
      sent.oneOff,
      {
        'kind': 'oneOff',
        'when': {'mode': 'scheduledDay', 'date': '2026-11-01'},
      },
      {
        'kind': 'oneOff',
        'when': {'mode': 'deadline', 'date': '2026-12-20'},
      },
      {'kind': 'afterCompletion', 'every': 2, 'unit': 'weeks', 'firstDue': '2026-11-20', 'end': '2027-06-30'},
      for (final rule in [
        {'pattern': 'interval', 'every': 2, 'unit': 'days'},
        {
          'pattern': 'weekdays',
          'every': 1,
          'weekdays': ['monday', 'thursday'],
        },
        {'pattern': 'dayOfMonth', 'every': 6, 'day': 31},
        {'pattern': 'nthWeekday', 'every': 3, 'ordinal': 'last', 'weekday': 'friday'},
      ])
        {'kind': 'calendar', 'from': '2026-03-01', 'end': '2028-12-31', 'rule': rule},
    ];
    for (final schedule in schedules) {
      final undated = schedule == sent.oneOff;
      final task = sent.task(
        'Bulk',
        notes: 'n',
        schedule: schedule,
        time: undated ? null : '20:30',
        policy: undated ? 'staysUntilHandled' : 'autoDiscard',
        assignee: 'vera',
        place: 'shelf',
      );
      expect(body(opened(task), placeChosen: true), {
        'title': 'Bulk',
        'notes': 'n',
        'schedule': schedule,
        'time_of_day': ?(undated ? null : '20:30'),
        'miss_policy': undated ? 'staysUntilHandled' : 'autoDiscard',
        'assignee_id': 'vera',
        'place_id': 'shelf',
      });
    }
  });

  test('a schedule with a part that this build does not know goes back as it came', () {
    for (final schedule in [
      {'kind': 'moonPhase', 'phase': 'full'},
      {
        'kind': 'oneOff',
        'when': {'mode': 'someday', 'by': 'summer'},
      },
      sent.afterCompletion(2, 'moons'),
      for (final rule in [
        {'pattern': 'tides', 'high': true},
        {'pattern': 'interval', 'every': 2, 'unit': 'moons'},
        {
          'pattern': 'weekdays',
          'every': 1,
          'weekdays': ['monday', 'eighthDay'],
        },
        {'pattern': 'nthWeekday', 'every': 3, 'ordinal': 'fifth', 'weekday': 'friday'},
        {'pattern': 'nthWeekday', 'every': 3, 'ordinal': 'last', 'weekday': 'eighthDay'},
      ])
        {'kind': 'calendar', 'from': '2026-03-01', 'end': '2028-12-31', 'rule': rule},
    ]) {
      final draft = opened(sent.task('A', schedule: schedule, time: '20:30', policy: 'autoDiscard'));
      expect(body(draft), {'title': 'A', 'schedule': schedule, 'time_of_day': '20:30', 'miss_policy': 'autoDiscard'});
      expect(draft.refusedPart(today, null), null);
    }
  });

  test('the fields of another kind start as for a new task and are kept while it is not chosen', () {
    final draft = opened(sent.task('A', schedule: sent.afterCompletion(2, 'weeks')));
    final oneOff = draft.copyWith(kind: Kind.oneOff);
    expect(schedule(oneOff), {
      'kind': 'oneOff',
      'when': {'mode': 'scheduledDay', 'date': today},
    });
    expect(schedule(oneOff.copyWith(kind: Kind.afterCompletion)), sent.afterCompletion(2, 'weeks'));
  });

  test('the weekdays go Monday first, and the end only while its switch is on', () {
    final draft = calendar.copyWith(
      pattern: Pattern.weekdays,
      chosenDays: {Weekday.sunday, Weekday.monday},
      endDate: '2027-01-01',
    );
    expect(schedule(draft), {
      'kind': 'calendar',
      'from': today,
      'rule': {
        'pattern': 'weekdays',
        'every': 1,
        'weekdays': ['monday', 'sunday'],
      },
    });
    expect(schedule(draft.copyWith(hasEnd: true)), containsPair('end', '2027-01-01'));
  });

  test('"Last done" takes the place of the first due date, and must be before today', () {
    final draft = repeating.copyWith(afterStart: AfterStart.lastDone);
    expect(draft.problem(today), ScheduleProblem.lastDone);
    expect(draft.copyWith(lastDone: today).problem(today), ScheduleProblem.lastDone);
    expect(draft.copyWith(lastDone: today).isLastDoneLate(today), true);
    expect(schedule(draft.copyWith(lastDone: '2026-12-01')), {
      'kind': 'afterCompletion',
      'every': 1,
      'unit': 'months',
      'lastDone': '2026-12-01',
    });
  });

  test('what is missing is told in the order of the form, and only for what is chosen', () {
    for (final (draft, problem) in [
      (blank, null),
      (blank.copyWith(date: ''), ScheduleProblem.date),
      (blank.copyWith(date: '', mode: DateMode.noDate, every: '', firstDue: ''), null),
      (repeating, null),
      (repeating.copyWith(every: '', firstDue: ''), ScheduleProblem.every),
      (repeating.copyWith(firstDue: '', hasEnd: true), ScheduleProblem.firstDue),
      (repeating.copyWith(hasEnd: true), ScheduleProblem.end),
      (calendar, null),
      (calendar.copyWith(pattern: Pattern.weekdays, calEvery: ''), ScheduleProblem.weekdays),
      (calendar.copyWith(pattern: Pattern.dayOfMonth, day: '32'), ScheduleProblem.day),
      (calendar.copyWith(pattern: Pattern.dayOfMonth, day: '15', calEvery: '1000'), ScheduleProblem.every),
      (calendar.copyWith(day: '99', calFrom: ''), ScheduleProblem.from),
      (calendar.copyWith(hasEnd: true), ScheduleProblem.end),
    ]) {
      expect(draft.problem(today), problem, reason: '$draft');
      expect(draft.schedule(today) == null, problem != null);
    }
    for (final bad in ['', '0', '1000', '-1', '1.5', 'abc', ' 2']) {
      expect(isEvery(bad), false, reason: bad);
    }
    expect(['1', '12', '999'].every(isEvery), true);
    expect(['', '0', '32', '1.5'].any(isDayOfMonth), false);
  });

  test('the policy follows the kind until the member chooses one', () {
    Draft change(Draft from, Draft to) => to.after(from);
    final toCalendar = change(blank, blank.copyWith(kind: Kind.calendar));
    expect(toCalendar.policy, MissPolicy.autoDiscard);
    expect(change(toCalendar, toCalendar.copyWith(kind: Kind.oneOff)).policy, MissPolicy.staysUntilHandled);

    // The card that is already chosen counts as a choice too.
    final chosen = change(toCalendar, toCalendar.copyWith(policyTouched: true));
    expect(change(chosen, chosen.copyWith(kind: Kind.oneOff)).policy, MissPolicy.autoDiscard);

    final stored = opened(sent.task('T', policy: 'autoDiscard', schedule: sent.afterCompletion(1, 'days')));
    expect(change(stored, stored.copyWith(kind: Kind.oneOff)).policy, MissPolicy.autoDiscard);
  });

  test('"No date" takes the time and the policy away', () {
    final timed = blank.copyWith(hasTime: true, timeOfDay: '20:30', missPolicy: MissPolicy.autoDiscard);
    final undated = timed.copyWith(mode: DateMode.noDate).after(timed);
    expect((undated.hasTime, undated.timeOfDay, undated.policy), (false, '', MissPolicy.staysUntilHandled));
    expect(undated.copyWith(mode: DateMode.deadline).after(undated).policy, MissPolicy.autoDiscard);
  });

  test('an edit sends the place only when the member chose it', () {
    final placed = blank.copyWith(placeId: 'shelf');
    expect(body(blank), isNot(anyOf(contains('no_place'), contains('place_id'))));
    expect(body(placed), containsPair('place_id', 'shelf'));
    expect(body(placed, placeChosen: false), isNot(contains('place_id')));
    expect(body(blank, placeChosen: false), isNot(contains('no_place')));
    expect(body(blank, placeChosen: true), containsPair('no_place', true));
  });

  test("the server's refusal of a schedule is put at the part that it is about", () {
    final ending = repeating.copyWith(hasEnd: true, endDate: '2027-01-01');
    final seeded = ending.copyWith(afterStart: AfterStart.lastDone, lastDone: '2026-11-01');
    for (final (draft, field, part) in [
      (blank, null, RefusedPart.date),
      (calendar, null, RefusedPart.rule),
      (calendar.copyWith(hasEnd: true, endDate: '2027-01-01'), null, RefusedPart.end),
      (ending, null, RefusedPart.firstDue),
      (ending.copyWith(endDate: '2026-12-01'), null, RefusedPart.end),
      (ending.copyWith(firstDue: '2026-12-10', endDate: '2026-12-05'), null, RefusedPart.end),
      (ending.copyWith(endDate: '2026-12-01'), 'afterCompletion.firstDue', RefusedPart.firstDue),
      (seeded, null, RefusedPart.lastDone),
      (seeded, 'afterCompletion.end', RefusedPart.end),
    ]) {
      expect(draft.refusedPart(today, field), part, reason: '$draft $field');
    }
  });

  group('a task that changed elsewhere', () {
    final base = calendar.copyWith(title: 'Mow', policyTouched: true, assigneeId: 'sam', placeId: 'kitchen');
    Draft merge(Draft mine, Draft theirs, {Draft? from, bool placeChosen = false}) =>
        mine.merged(base: from ?? base, theirs: theirs, placeChosen: placeChosen);

    final theirs = base.copyWith(
      title: 'Rake',
      notes: 'Theirs',
      hasTime: true,
      timeOfDay: '08:00',
      hasEnd: true,
      endDate: '2027-02-01',
      pattern: Pattern.weekdays,
      calEvery: '3',
      calUnit: IntervalUnit.months,
      chosenDays: {Weekday.friday},
      day: '9',
      ordinal: NthWeekdayRuleOrdinal.last,
      weekday: Weekday.sunday,
      calFrom: '2027-01-01',
      missPolicy: MissPolicy.staysUntilHandled,
      assigneeId: 'alex',
      placeId: 'garage',
    );

    test('is taken whole when nothing was changed here', () {
      expect(merge(base, theirs), theirs);
      final after = base.copyWith(kind: Kind.afterCompletion, every: '4', unit: IntervalUnit.days, firstDue: today);
      expect(merge(base, after), after);
    });

    test('keeps each field that was changed here', () {
      final mine = base.copyWith(title: 'Mine', assigneeId: '', hasEnd: true, endDate: '2027-03-01');
      expect(merge(mine, theirs), theirs.copyWith(title: 'Mine', assigneeId: '', endDate: '2027-03-01'));
      expect(merge(base.copyWith(notes: 'Mine'), theirs), theirs.copyWith(notes: 'Mine'));
      expect(merge(base.copyWith(placeId: ''), theirs, placeChosen: true).placeId, '');
      expect(merge(base, theirs, placeChosen: true).placeId, 'kitchen', reason: 'chosen, though it is the same');
    });

    test('keeps the schedule that a field changed here belongs to', () {
      final weekly = base.copyWith(pattern: Pattern.weekdays, chosenDays: {Weekday.monday});
      final other = weekly.copyWith(kind: Kind.oneOff, pattern: Pattern.dayOfMonth, calEvery: '6', notes: 'Theirs');
      final mine = weekly.copyWith(chosenDays: {Weekday.monday, Weekday.tuesday});
      expect(
        merge(mine, other, from: weekly),
        other.copyWith(
          kind: Kind.calendar,
          pattern: Pattern.weekdays,
          chosenDays: mine.chosenDays,
          calEvery: weekly.calEvery,
        ),
      );
      final once = blank.copyWith(date: '2026-12-05');
      final dated = once.copyWith(date: '2026-12-09');
      expect(merge(dated, once.copyWith(mode: DateMode.noDate), from: once), dated);
    });

    test('keeps the numbers of a kind with their unit when the task became another kind', () {
      final weeks = blank.copyWith(kind: Kind.afterCompletion, every: '2', unit: IntervalUnit.weeks, hasEnd: true);
      final from = weeks.copyWith(firstDue: '2026-12-09', endDate: '2027-02-01');
      final mine = from.copyWith(every: '6');
      expect(merge(mine, blank.copyWith(title: 'Theirs'), from: from), mine.copyWith(title: 'Theirs'));
    });

    test('does not add what follows a choice made here', () {
      final mine = base.copyWith(pattern: Pattern.dayOfMonth, day: '12');
      final merged = merge(mine, theirs);
      expect((merged.pattern, merged.day, merged.calEvery), (Pattern.dayOfMonth, '12', base.calEvery));
      expect((merged.title, merged.calFrom, merged.endDate), ('Rake', '2027-01-01', '2027-02-01'));
    });

    group('does not go back to an old value that was not touched here', () {
      final once = blank.copyWith(date: '2026-12-05', hasTime: true, timeOfDay: '08:00', policyTouched: true);

      test('when a time was typed and the date mode changed', () {
        final mine = once.copyWith(timeOfDay: '09:00');
        final theirs = once.copyWith(mode: DateMode.deadline);
        expect(merge(mine, theirs, from: once), theirs.copyWith(timeOfDay: '09:00'));
      });

      test('when a date was typed and the date mode changed', () {
        final mine = once.copyWith(date: '2026-12-09');
        final theirs = once.copyWith(mode: DateMode.deadline);
        expect(merge(mine, theirs, from: once), theirs.copyWith(date: '2026-12-09'));
      });

      test('when a date mode was chosen and the date changed', () {
        final mine = once.copyWith(mode: DateMode.deadline);
        final theirs = once.copyWith(date: '2026-12-20');
        expect(merge(mine, theirs, from: once), theirs.copyWith(mode: DateMode.deadline));
      });

      test('when a time was typed and the task became another kind', () {
        final daily = once.copyWith(kind: Kind.calendar);
        final mine = daily.copyWith(timeOfDay: '09:00');
        final theirs = once.copyWith(date: '2026-12-20');
        expect(merge(mine, theirs, from: daily), theirs.copyWith(timeOfDay: '09:00'));
      });

      test('when both chose the same kind or pattern', () {
        final daily = once.copyWith(kind: Kind.calendar);
        final dated = once.copyWith(date: '2026-12-20');
        expect(merge(daily.copyWith(kind: Kind.oneOff), dated, from: daily), dated);
        final weekdays = daily.copyWith(pattern: Pattern.weekdays, chosenDays: {Weekday.monday}, calEvery: '3');
        expect(merge(daily.copyWith(pattern: Pattern.weekdays), weekdays, from: daily), weekdays);
      });

      test('when a number was typed and what it counts did not change', () {
        final monthly = once.copyWith(kind: Kind.calendar, pattern: Pattern.dayOfMonth, day: '5');
        final nth = monthly.copyWith(pattern: Pattern.nthWeekday, day: '1', weekday: Weekday.friday);
        expect(merge(monthly.copyWith(calEvery: '2'), nth, from: monthly), nth.copyWith(calEvery: '2'));
      });
    });

    test('keeps the choices that a typed date or time needs to be seen', () {
      final once = blank.copyWith(date: '2026-12-05', hasTime: true, timeOfDay: '08:00', policyTouched: true);
      // A task with no date has no date and no time of its own.
      final undated = blank.copyWith(mode: DateMode.noDate, policyTouched: true);
      final timed = once.copyWith(timeOfDay: '09:00');
      expect(merge(timed, undated, from: once), timed);
      final dated = once.copyWith(date: '2026-12-09');
      expect(merge(dated, undated, from: once), dated.copyWith(hasTime: false, timeOfDay: ''));
    });
  });
}
