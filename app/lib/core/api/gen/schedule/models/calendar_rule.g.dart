// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'calendar_rule.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

IntervalRule _$IntervalRuleFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    allowedKeys: const ['every', 'unit'],
    requiredKeys: const ['every', 'unit'],
    disallowNullValues: const ['unit'],
  );
  return IntervalRule(
    every: IntervalRule._read_every(json['every']),
    unit: IntervalRule._read_unit(json['unit']),
  );
}

Map<String, dynamic> _$IntervalRuleToJson(IntervalRule instance) =>
    <String, dynamic>{
      'every': IntervalRule._write_every(instance.every),
      'unit': ?IntervalRule._write_unit(instance.unit),
    };

WeekdaysRule _$WeekdaysRuleFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    allowedKeys: const ['every', 'weekdays'],
    requiredKeys: const ['every', 'weekdays'],
    disallowNullValues: const ['weekdays'],
  );
  return WeekdaysRule(
    every: WeekdaysRule._read_every(json['every']),
    weekdays: WeekdaysRule._read_weekdays(json['weekdays']),
  );
}

Map<String, dynamic> _$WeekdaysRuleToJson(WeekdaysRule instance) =>
    <String, dynamic>{
      'every': WeekdaysRule._write_every(instance.every),
      'weekdays': ?WeekdaysRule._write_weekdays(instance.weekdays),
    };

DayOfMonthRule _$DayOfMonthRuleFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    allowedKeys: const ['every', 'day'],
    requiredKeys: const ['every', 'day'],
    disallowNullValues: const ['day'],
  );
  return DayOfMonthRule(
    every: DayOfMonthRule._read_every(json['every']),
    day: DayOfMonthRule._read_day(json['day']),
  );
}

Map<String, dynamic> _$DayOfMonthRuleToJson(DayOfMonthRule instance) =>
    <String, dynamic>{
      'every': DayOfMonthRule._write_every(instance.every),
      'day': ?DayOfMonthRule._write_day(instance.day),
    };

NthWeekdayRule _$NthWeekdayRuleFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    allowedKeys: const ['every', 'ordinal', 'weekday'],
    requiredKeys: const ['every', 'ordinal', 'weekday'],
    disallowNullValues: const ['ordinal', 'weekday'],
  );
  return NthWeekdayRule(
    every: NthWeekdayRule._read_every(json['every']),
    ordinal: NthWeekdayRule._read_ordinal(json['ordinal']),
    weekday: NthWeekdayRule._read_weekday(json['weekday']),
  );
}

Map<String, dynamic> _$NthWeekdayRuleToJson(NthWeekdayRule instance) =>
    <String, dynamic>{
      'every': NthWeekdayRule._write_every(instance.every),
      'ordinal': ?NthWeekdayRule._write_ordinal(instance.ordinal),
      'weekday': ?NthWeekdayRule._write_weekday(instance.weekday),
    };
