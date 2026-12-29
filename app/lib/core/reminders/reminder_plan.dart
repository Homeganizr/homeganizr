import 'package:flutter/foundation.dart';

import '../api/gen/homeganizr_api.dart';
import '../format/days.dart';
import '../format/format.dart';
import '../household/household_clock.dart';
import '../l10n/l10n.dart';
import 'reminder.dart';
import 'reminder_choices.dart';

/// How many days are planned, today included. A phone that reads nothing for longer goes quiet.
const plannedDays = 7;

/// The most titles that a summary names.
const _named = 3;

/// What the phone last read of the tasks.
typedef ReminderTasks = ({Now now, Upcoming upcoming});

/// What the phone last read of the things.
typedef ReminderThings = ({ExpiringItems expiring, LowItems low});

/// What to remind a member of.
@immutable
class ReminderPlan {
  const ReminderPlan({required this.kinds, required this.reminders});

  /// The kinds that this plan speaks for. Another kind was not read yet: what waits of it stays.
  final Set<ReminderKind> kinds;

  /// Everything from today on, also what was due earlier today: that is not sent any more, but it may still be shown.
  final List<Reminder> reminders;
}

typedef _Due = ({String task, String title, String? time, String? assignee, List<TaskPlace> places});

/// Decides what the member is reminded of. It names only what is still to do on a day that has not passed, and says
/// nothing of a time that has. [tasks] and [things] are null while they were not read.
ReminderPlan planReminders({
  required ReminderChoices choices,
  required Me me,
  required AppLocalizations texts,
  required Format format,
  required HouseholdClock clock,
  required DateTime now,
  ReminderTasks? tasks,
  ReminderThings? things,
}) {
  final today = clock.dayAt(now);
  // Without the household's time zone, no moment is right.
  if (today == null) return ReminderPlan(kinds: ReminderKind.values.toSet(), reminders: const []);
  final last = addDays(today, plannedDays - 1);
  bool isPlanned(String day) => day.compareTo(today) >= 0 && day.compareTo(last) <= 0;

  final reminders = <Reminder>[];
  if (tasks != null) {
    for (final MapEntry(key: day, value: all) in _days(tasks).entries) {
      if (!isPlanned(day)) continue;
      final due = [
        for (final one in all)
          if (choices.whose.matches(assignee: one.assignee, own: me.member.id)) one,
      ];
      if (choices.tasks) {
        for (final one in due) {
          final time = one.time;
          if (time == null) continue;
          reminders.add(
            Reminder(
              id: Reminder.idOf(ReminderKind.task, '${one.task} $day'),
              at: clock.momentOf(day, time)!,
              channel: texts.remindersTasks,
              title: one.title,
              body: [
                format.time(time),
                if (one.places.isNotEmpty) format.list([for (final place in one.places) place.name]),
              ].join(' · '),
              opens: '/tasks/${one.task}',
            ),
          );
        }
      }
      if (choices.morning) {
        // At that hour, an earlier time has passed.
        final ahead = [
          for (final one in due)
            if (one.time == null || one.time!.compareTo(choices.hour) >= 0) one.title,
        ];
        if (ahead.isNotEmpty) {
          reminders.add(
            Reminder(
              id: Reminder.idOf(ReminderKind.morning, day),
              at: clock.momentOf(day, choices.hour)!,
              channel: texts.remindersMorning,
              title: texts.remindersSummaryTitle(count: ahead.length),
              body: ahead.length <= _named
                  ? format.list(ahead)
                  : texts.remindersSummaryMore(names: ahead.take(_named).join(', '), count: ahead.length - _named),
              opens: '/now',
            ),
          );
        }
      }
    }
  }
  if (choices.things && things != null) {
    final words = switch ((things.low.items.isNotEmpty, things.expiring.items.isNotEmpty)) {
      (true, true) => texts.remindersThingsBoth,
      (true, false) => texts.remindersThingsLow,
      (false, true) => texts.remindersThingsExpiring,
      (false, false) => null,
    };
    // What is on a list stays there until somebody changes the thing.
    for (var day = today; words != null && isPlanned(day); day = addDays(day, 1)) {
      reminders.add(
        Reminder(
          id: Reminder.idOf(ReminderKind.things, day),
          at: clock.momentOf(day, choices.hour)!,
          channel: texts.remindersThings,
          title: texts.remindersThings,
          body: words,
          opens: '/things',
        ),
      );
    }
  }
  return ReminderPlan(
    kinds: {
      if (tasks != null || !choices.tasks) ReminderKind.task,
      if (tasks != null || !choices.morning) ReminderKind.morning,
      if (things != null || !choices.things) ReminderKind.things,
    },
    reminders: reminders,
  );
}

/// The tasks of each day, in the server's order. What is still open from an earlier day is on none, and neither is what
/// has no date.
Map<String, List<_Due>> _days(ReminderTasks tasks) {
  final known = {for (final task in tasks.upcoming.tasks) task.id: task};
  return {
    // A read of each side of midnight: Now is the newer one for its own day.
    for (final day in tasks.upcoming.days)
      day.date: [
        for (final entry in day.entries)
          if (known[entry.taskId] case final task?)
            (
              task: task.id,
              title: task.title,
              time: task.timeOfDay?.value,
              assignee: task.assignee?.id,
              places: task.places,
            ),
      ],
    tasks.now.today: [
      for (final entry in tasks.now.dueToday)
        (
          task: entry.taskId,
          title: entry.title,
          time: entry.timeOfDay?.value,
          assignee: entry.assignee?.id,
          places: entry.places,
        ),
    ],
  };
}
