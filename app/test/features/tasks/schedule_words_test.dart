import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/api/gen/homeganizr_api.dart';
import 'package:homeganizr/core/format/format.dart';
import 'package:homeganizr/core/l10n/gen/app_localizations.dart';
import 'package:homeganizr/features/tasks/schedule_words.dart';

import 'entries.dart' as sent;

void main() {
  String? words(Map<String, Object?> schedule, {String language = 'en', String? since}) {
    final words = ScheduleWords(lookupAppLocalizations(Locale(language)), Format(language));
    return switch (TaskSchedule.fromJson(schedule)) {
      final AfterCompletionSchedule schedule => words.afterCompletion(schedule, since: since),
      final CalendarSchedule schedule => words.calendar(schedule, since: since),
      _ => throw StateError('no words'),
    }?.replaceAll('\u00a0', ' ');
  }

  test('after completion, in each unit', () {
    expect(words(sent.afterCompletion(1, 'days')), "Every day after it's done");
    expect(words(sent.afterCompletion(2, 'weeks')), "Every 2 weeks after it's done");
    expect(words(sent.afterCompletion(1, 'months')), "Every month after it's done");
    expect(words(sent.afterCompletion(3, 'years')), "Every 3 years after it's done");
  });

  test('after completion, still open from an earlier day', () {
    for (final (unit, said) in [
      ('days', '2 days'),
      ('weeks', '2 weeks'),
      ('months', '2 months'),
      ('years', '2 years'),
    ]) {
      expect(
        words(sent.afterCompletion(2, unit), since: 'Sat 28 Nov'),
        "Since Sat 28 Nov · every $said after it's done",
      );
    }
  });

  test('each rule of the calendar', () {
    for (final (rule, said) in <(Map<String, Object?>, String)>[
      ({'pattern': 'interval', 'every': 1, 'unit': 'days'}, 'Every day'),
      ({'pattern': 'interval', 'every': 2, 'unit': 'weeks'}, 'Every 2 weeks'),
      ({'pattern': 'interval', 'every': 1, 'unit': 'months'}, 'Every month'),
      ({'pattern': 'interval', 'every': 3, 'unit': 'years'}, 'Every 3 years'),
      (
        {
          'pattern': 'weekdays',
          'every': 1,
          'weekdays': ['thursday', 'monday'],
        },
        'Monday and Thursday, every week',
      ),
      ({'pattern': 'dayOfMonth', 'every': 6, 'day': 2}, 'The 2nd, every 6 months'),
      (
        {'pattern': 'nthWeekday', 'every': 3, 'ordinal': 'first', 'weekday': 'wednesday'},
        'First Wednesday, every 3 months',
      ),
    ]) {
      expect(words(sent.calendar(rule)), said);
    }
  });

  test('the calendar, after "Since"', () {
    final rule = sent.calendar({'pattern': 'dayOfMonth', 'every': 1, 'day': 2});
    expect(words(rule, since: 'Wed 2 Dec'), 'Since Wed 2 Dec · the 2nd, every month');
  });

  test('French and Spanish', () {
    final rule = sent.calendar({
      'pattern': 'weekdays',
      'every': 2,
      'weekdays': ['monday', 'sunday'],
    });
    expect(words(rule, language: 'fr'), startsWith('Lundi et dimanche'));
    expect(words(rule, language: 'es'), startsWith('Lunes y domingo'));
  });

  test('a rule that this build does not know has no words', () {
    expect(words(sent.calendar({'pattern': 'fullMoon', 'every': 1})), isNull);
    expect(words(sent.afterCompletion(1, 'fortnights')), isNull);
  });
}
