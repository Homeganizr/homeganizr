import '../../core/api/gen/homeganizr_api.dart';

import '../../core/format/format.dart';
import '../../core/l10n/l10n.dart';

/// The words that a row writes for a task's schedule, so that a task reads the same on every list.
///
/// Each function gives one whole message for each pattern, never pieces put together. With [since], "Since Sat 28 Nov"
/// stands before it. Null: the server sent a kind of schedule that this build does not know, and the row shows no line.
class ScheduleWords {
  const ScheduleWords(this._texts, this._format);

  final AppLocalizations _texts;
  final Format _format;

  /// "Every 2 weeks after it's done"
  String? afterCompletion(AfterCompletionSchedule schedule, {String? since}) {
    final count = schedule.every.value;
    return switch (schedule.unit) {
      IntervalUnit.days when since != null => _texts.screensNowMetaSinceEveryDays(count: count, date: since),
      IntervalUnit.weeks when since != null => _texts.screensNowMetaSinceEveryWeeks(count: count, date: since),
      IntervalUnit.months when since != null => _texts.screensNowMetaSinceEveryMonths(count: count, date: since),
      IntervalUnit.years when since != null => _texts.screensNowMetaSinceEveryYears(count: count, date: since),
      IntervalUnit.days => _texts.screensNowMetaEveryDays(count: count),
      IntervalUnit.weeks => _texts.screensNowMetaEveryWeeks(count: count),
      IntervalUnit.months => _texts.screensNowMetaEveryMonths(count: count),
      IntervalUnit.years => _texts.screensNowMetaEveryYears(count: count),
      _ => null,
    };
  }

  /// "Monday and Thursday, every 2 weeks"
  String? calendar(CalendarSchedule schedule, {String? since}) {
    final rule = _rule(schedule.rule);
    if (rule == null) return null;
    return since == null ? _format.upperFirst(rule) : _texts.screensNowMetaSinceCalendar(date: since, rule: rule);
  }

  String? _rule(CalendarRule rule) => switch (rule) {
    IntervalRule(:final every, unit: IntervalUnit.days) => _texts.screensNowMetaCalEveryDays(count: every.value),
    IntervalRule(:final every, unit: IntervalUnit.weeks) => _texts.screensNowMetaCalEveryWeeks(count: every.value),
    IntervalRule(:final every, unit: IntervalUnit.months) => _texts.screensNowMetaCalEveryMonths(count: every.value),
    IntervalRule(:final every, unit: IntervalUnit.years) => _texts.screensNowMetaCalEveryYears(count: every.value),
    WeekdaysRule(:final every, weekdays: final chosen) => _texts.screensNowMetaCalWeekdays(
      count: every.value,
      // In the order of the week, whatever the order in the answer.
      weekdays: _format.list([
        for (final (index, day) in weekdays.indexed)
          if (chosen.contains(day)) _format.weekdayAt(index),
      ]),
    ),
    DayOfMonthRule(:final every, :final day) => _texts.screensNowMetaCalDay(
      count: every.value,
      day: _format.dayOrdinal(day),
    ),
    NthWeekdayRule(:final every, :final ordinal, :final weekday) => switch ((
      _ordinal(ordinal),
      weekdays.indexOf(weekday),
    )) {
      (final nth?, final index) when index >= 0 => _texts.screensNowMetaCalNth(
        count: every.value,
        nth: nth,
        weekday: _format.weekdayAt(index),
      ),
      _ => null,
    },
    _ => null,
  };

  String? _ordinal(NthWeekdayRuleOrdinal ordinal) => switch (ordinal) {
    NthWeekdayRuleOrdinal.first => _texts.calendarOrdinalFirst,
    NthWeekdayRuleOrdinal.second => _texts.calendarOrdinalSecond,
    NthWeekdayRuleOrdinal.third => _texts.calendarOrdinalThird,
    NthWeekdayRuleOrdinal.fourth => _texts.calendarOrdinalFourth,
    NthWeekdayRuleOrdinal.last => _texts.calendarOrdinalLast,
    _ => null,
  };
}

/// The week as the contract lists it and the app shows it: Monday first.
const weekdays = <Weekday>[
  Weekday.monday,
  Weekday.tuesday,
  Weekday.wednesday,
  Weekday.thursday,
  Weekday.friday,
  Weekday.saturday,
  Weekday.sunday,
];
