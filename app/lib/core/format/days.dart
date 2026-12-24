/// Calendar days as the server writes them (`2026-12-05`), counted as plain dates: the time zone of the device plays no
/// part.
library;

DateTime _utc(String day) {
  final [year, month, date] = day.split('-').map(int.parse).toList();
  return DateTime.utc(year, month, date);
}

/// The calendar day of a moment, read in UTC.
String dayOfUtc(DateTime at) => at.toUtc().toIso8601String().substring(0, 10);

/// The day [count] days after [day], or before it when [count] is negative.
String addDays(String day, int count) => dayOfUtc(_utc(day).add(Duration(days: count)));

/// Whole days from [from] to [to].
int daysBetween(String from, String to) => _utc(to).difference(_utc(from)).inDays;

/// The place of the day in its week: 0 for Monday, 6 for Sunday.
int weekdayIndex(String day) => _utc(day).weekday - 1;

/// The Monday of the week that holds the day.
String mondayOf(String day) => addDays(day, -weekdayIndex(day));

/// How many weeks, Monday to Sunday, the week of [day] is after the week of [today].
int weeksAfter(String today, String day) => daysBetween(mondayOf(today), mondayOf(day)) ~/ 7;

int dayOfMonth(String day) => _utc(day).day;

int monthOf(String day) => _utc(day).month;

int yearOf(String day) => _utc(day).year;
