import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderListenableSelect;
import 'package:intl/intl.dart' show NumberFormat;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../api/gen/homeganizr_api.dart';
import '../l10n/gen/app_localizations.dart';
import '../l10n/language.dart';
import '../session/session.dart';
import 'days.dart';

part 'format.g.dart';

/// Dates, times and numbers in the person's language and time format. A screen never writes one by hand.
///
/// A day is a string as the server writes it (`2026-12-05`), and stays that day in every time zone.
@riverpod
Format format(Ref ref) {
  final language = ref.watch(currentLanguageProvider).languageCode;
  final timeFormat = ref.watch(sessionProvider.select((session) => session.me?.member.timeFormat));
  return Format(language, timeFormat: timeFormat);
}

/// The names of a language and how it puts a date together, as the server's own sentences do.
class _Words {
  const _Words({
    required this.weekdays,
    required this.shortWeekdays,
    required this.months,
    required this.shortMonths,
    required this.first,
    this.of = ' ',
  });

  /// Monday first.
  final List<String> weekdays;
  final List<String> shortWeekdays;
  final List<String> months;
  final List<String> shortMonths;

  /// The first day of a month.
  final String first;

  /// What stands between a day, a long month and a year.
  final String of;
}

const _words = {
  'en': _Words(
    weekdays: ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'],
    shortWeekdays: ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
    months: [
      'January', 'February', 'March', 'April', 'May', 'June', //
      'July', 'August', 'September', 'October', 'November', 'December',
    ],
    shortMonths: ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'],
    first: '1',
  ),
  'fr': _Words(
    weekdays: ['lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi', 'dimanche'],
    shortWeekdays: ['lun.', 'mar.', 'mer.', 'jeu.', 'ven.', 'sam.', 'dim.'],
    months: [
      'janvier', 'février', 'mars', 'avril', 'mai', 'juin', //
      'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre',
    ],
    shortMonths: [
      'janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin', //
      'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.',
    ],
    first: '1er',
  ),
  'es': _Words(
    weekdays: ['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'],
    shortWeekdays: ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'],
    months: [
      'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', //
      'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre',
    ],
    shortMonths: ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sept', 'oct', 'nov', 'dic'],
    first: '1',
    of: ' de ',
  ),
};

/// The device's own day of a moment, for a moment that the server names, such as the last use of a device.
String dayOnDevice(DateTime at) {
  final local = at.toLocal();
  return dayOfUtc(DateTime.utc(local.year, local.month, local.day));
}

/// The device's own time of a moment, as the server writes a time (`20:00`): give it to [Format.time].
String timeOnDevice(DateTime at) {
  final local = at.toLocal();
  return '${'${local.hour}'.padLeft(2, '0')}:${'${local.minute}'.padLeft(2, '0')}';
}

class Format {
  /// Without a [timeFormat], the one of the language: 12-hour in English, 24-hour in the others.
  Format(this.language, {TimeFormat? timeFormat})
    : is12Hour = (timeFormat ?? (language == 'en' ? TimeFormat.h12 : TimeFormat.h24)) == TimeFormat.h12,
      _w = _words[language]!,
      _texts = lookupAppLocalizations(supportedLanguages.firstWhere((l) => l.languageCode == language));

  final String language;

  /// Times are written with AM and PM.
  final bool is12Hour;
  final _Words _w;
  final AppLocalizations _texts;

  String _date(String day) => switch (dayOfMonth(day)) {
    1 => _w.first,
    final date => '$date',
  };

  String _month(String day) => _w.months[monthOf(day) - 1];

  /// The year, only when it is not the year of [today], so that nobody takes the date for one of this year.
  String _year(String day, String? today, String before) =>
      today != null && yearOf(day) != yearOf(today) ? '$before${yearOf(day)}' : '';

  /// "Wednesday 2 December 2026"
  String longDay(String day) => '${weekday(day)} ${dayMonth(day)}${_w.of}${yearOf(day)}';

  /// "Wed 2 Dec", with the year when it is not the year of [today].
  String shortDay(String day, {String? today}) =>
      '${_w.shortWeekdays[weekdayIndex(day)]} ${_date(day)} ${_w.shortMonths[monthOf(day) - 1]}${_year(day, today, ' ')}';

  /// "Wed 2 Dec 2026"
  String shortDayWithYear(String day) => '${shortDay(day)} ${yearOf(day)}';

  /// "December 2026"
  String monthYear(String day) => '${_month(day)}${_w.of}${yearOf(day)}';

  /// "2 December", with the year when it is not the year of [today].
  String dayMonth(String day, {String? today}) => '${_date(day)}${_w.of}${_month(day)}${_year(day, today, _w.of)}';

  /// "2 Dec 2026", in Spanish "2 de dic de 2026".
  String shortDayMonthYear(String day) =>
      '${_date(day)}${_w.of}${_w.shortMonths[monthOf(day) - 1]}${_w.of}${yearOf(day)}';

  /// "Wednesday 2 December", with the year when it is not the year of [today].
  String weekdayDayMonth(String day, {String? today}) => '${weekday(day)} ${dayMonth(day, today: today)}';

  /// "2 Dec", without a stop, for a small label.
  String dayMonthShort(String day) => '${_date(day)} ${monthShort(day)}';

  /// "Dec", without a stop.
  String monthShort(String day) => _w.shortMonths[monthOf(day) - 1].replaceAll('.', '');

  /// "Wed", without a stop, for the tile of a date.
  String weekdayShort(String day) => _w.shortWeekdays[weekdayIndex(day)].replaceAll('.', '');

  /// "Wednesday"
  String weekday(String day) => weekdayAt(weekdayIndex(day));

  /// A weekday by its place in the week: 0 is Monday.
  String weekdayAt(int index) => _w.weekdays[index];

  /// "We": two letters, for a small key. The seven differ from each other in each language.
  String weekdayKey(int index) => _w.shortWeekdays[index].substring(0, 2);

  /// "2nd" in English, "1er" then plain numbers in French, plain numbers in Spanish.
  String dayOrdinal(int day) {
    if (language != 'en') return day == 1 ? _w.first : '$day';
    if (day % 100 >= 11 && day % 100 <= 13) return '${day}th';
    return switch (day % 10) {
      1 => '${day}st',
      2 => '${day}nd',
      3 => '${day}rd',
      _ => '${day}th',
    };
  }

  /// "8:00 PM" or "20:00", for a time as the server writes it (`20:00`).
  String time(String time) {
    if (!is12Hour) return time;
    final hour = int.parse(time.substring(0, 2));
    final minute = time.substring(3);
    final shown = '${(hour + 11) % 12 + 1}';
    return hour < 12 ? _texts.timeAm(hour: shown, minute: minute) : _texts.timePm(hour: shown, minute: minute);
  }

  /// "1,234.5"
  String number(num value) => switch (NumberFormat.decimalPattern(language).format(value)) {
    // Spanish leaves a number of four digits together.
    final text when language == 'es' && value.abs() < 10000 => text.replaceAll('.', ''),
    final text => text,
  };

  /// "Monday, Wednesday, and Sunday"
  String list(List<String> items) {
    if (items.length < 2) return items.join();
    final last = items.last;
    final start = items.sublist(0, items.length - 1).join(', ');
    return switch (language) {
      'fr' => '$start et $last',
      // "e" before the sound "i": "Ana e Inés", but "agua y hielo".
      'es' => '$start ${RegExp('^(i|hi(?!e|a))', caseSensitive: false).hasMatch(last) ? 'e' : 'y'} $last',
      _ => '$start${items.length > 2 ? ',' : ''} and $last',
    };
  }

  /// "Every 2 weeks" from "every 2 weeks".
  String upperFirst(String text) => text.isEmpty ? '' : text.substring(0, 1).toUpperCase() + text.substring(1);
}
