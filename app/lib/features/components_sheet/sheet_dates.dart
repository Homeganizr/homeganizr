import '../../design/design.dart';

const _days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

String weekday(DateTime day) => _days[day.weekday - 1];
String longDate(DateTime day) => '${weekday(day)} ${day.day} ${_months[day.month - 1]} ${day.year}';
String shortDate(DateTime day) =>
    '${weekday(day).substring(0, 3)} ${day.day} ${_months[day.month - 1].substring(0, 3)}';

/// A sample of "In plain words": what the server answers for the schedules of the React app's sheet, counted from
/// [today] as there. The words are written here, since this sheet has no server.
List<(String, SchedulePlain)> scheduleSamples(DateTime today) {
  DateTime inDays(int days) => DateTime(today.year, today.month, today.day + days);
  DateTime lastOf(int months, int day) {
    final last = DateTime(today.year, today.month + months + 1, 0).day;
    return DateTime(today.year, today.month + months, day > last ? last : day);
  }

  DateTime firstWednesday(int months) {
    final first = DateTime(today.year, today.month + months);
    return DateTime(first.year, first.month, 1 + (DateTime.wednesday - first.weekday) % 7);
  }

  NextDate next(DateTime day) => NextDate(
    weekday: weekday(day).substring(0, 3),
    date: '${day.day} ${_months[day.month - 1].substring(0, 3)} ${day.year}',
    semanticDate: longDate(day),
  );

  SchedulePlain answer(String sentence, {String? note, List<DateTime> days = const [], String? more}) => SchedulePlain(
    label: 'In plain words',
    sentence: sentence,
    note: note,
    datesLabel: days.isEmpty ? null : 'Next dates',
    dates: [for (final day in days) next(day)],
    more: more,
  );

  final inAMonth = DateTime(today.year, today.month + 1, today.day);
  final inAWeek = inDays(7);
  final fixed =
      'Counted from ${longDate(today)}. Fixed to the calendar: doing it early or late never moves the next one.';
  final weekdays = [for (var i = 0; i < 14; i++) inDays(i)]
      .where((day) => day.weekday == DateTime.monday || day.weekday == DateTime.thursday)
      .take(3)
      .toList();
  final lastDays = [for (var i = 0; i < 4; i++) lastOf(i, 31)]
      .where((day) => !day.isBefore(inDays(0)))
      .take(3)
      .toList();
  final wednesdays = [for (var i = 0; i < 4; i++) firstWednesday(i * 3)]
      .where((day) => !day.isBefore(inDays(0)))
      .take(3)
      .toList();

  return [
    ('Once, on a day', answer('Once, on ${longDate(inAMonth)}.', days: [inAMonth])),
    ('Once, no date', answer('Once, whenever it gets done.', note: 'No date. It waits on the list.')),
    (
      'After completion',
      answer(
        'Every month, counted from the day it was last done.',
        note: 'First due ${longDate(inAWeek)}. Done early or late, the next one moves with it.',
        days: [
          inAWeek,
          DateTime(inAWeek.year, inAWeek.month + 1, inAWeek.day),
          if (inAWeek.day <= 28)
            DateTime(inAWeek.year, inAWeek.month + 2, inAWeek.day)
          else
            DateTime(inAWeek.year, inAWeek.month + 3, 0),
        ],
        more: 'If each one is done on its day. Done early or late, the rest move with it.',
      ),
    ),
    (
      'Every N weeks',
      answer(
        'Every 2 weeks, counted from ${longDate(today)}.',
        note: 'Fixed to the calendar: doing it early or late never moves the next one.',
        days: [today, inDays(14), inDays(28)],
      ),
    ),
    ('Weekdays', answer('Monday and Thursday, every week.', note: fixed, days: weekdays)),
    (
      'Day of the month',
      answer('The 31st of the month, every month. In shorter months, the last day.', note: fixed, days: lastDays),
    ),
    ('Nth weekday', answer('The first Wednesday of the month, every 3 months.', note: fixed, days: wednesdays)),
    (
      'A schedule the server cannot use',
      SchedulePlain.problem(label: 'In plain words', message: 'The end date must not be before ${longDate(today)}.'),
    ),
  ];
}
