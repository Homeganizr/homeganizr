// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'task_schedule.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

OneOffSchedule _$OneOffScheduleFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    allowedKeys: const ['when'],
    requiredKeys: const ['when'],
    disallowNullValues: const ['when'],
  );
  return OneOffSchedule(
    when2: OneOffWhen.fromJson(json['when'] as Map<String, dynamic>),
  );
}

Map<String, dynamic> _$OneOffScheduleToJson(OneOffSchedule instance) =>
    <String, dynamic>{'when': instance.when2.toJson()};

AfterCompletionInput _$AfterCompletionInputFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    allowedKeys: const ['every', 'unit', 'firstDue', 'lastDone', 'end'],
    requiredKeys: const ['every', 'unit'],
    disallowNullValues: const ['unit', 'firstDue', 'lastDone', 'end'],
  );
  return AfterCompletionInput(
    every: AfterCompletionInput._read_every(json['every']),
    unit: AfterCompletionInput._read_unit(json['unit']),
    firstDue: json['firstDue'] as String?,
    lastDone: json['lastDone'] as String?,
    end: json['end'] as String?,
  );
}

Map<String, dynamic> _$AfterCompletionInputToJson(
  AfterCompletionInput instance,
) => <String, dynamic>{
  'every': AfterCompletionInput._write_every(instance.every),
  'unit': ?AfterCompletionInput._write_unit(instance.unit),
  'firstDue': ?instance.firstDue,
  'lastDone': ?instance.lastDone,
  'end': ?instance.end,
};

CalendarSchedule _$CalendarScheduleFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    allowedKeys: const ['from', 'end', 'rule'],
    requiredKeys: const ['from', 'rule'],
    disallowNullValues: const ['from', 'end', 'rule'],
  );
  return CalendarSchedule(
    from: json['from'] as String,
    end: json['end'] as String?,
    rule: CalendarRule.fromJson(json['rule'] as Map<String, dynamic>),
  );
}

Map<String, dynamic> _$CalendarScheduleToJson(CalendarSchedule instance) =>
    <String, dynamic>{
      'from': instance.from,
      'end': ?instance.end,
      'rule': instance.rule.toJson(),
    };

AfterCompletionSchedule _$AfterCompletionScheduleFromJson(
  Map<String, dynamic> json,
) {
  $checkKeys(
    json,
    allowedKeys: const ['every', 'unit', 'firstDue', 'end'],
    requiredKeys: const ['every', 'unit', 'firstDue'],
    disallowNullValues: const ['unit', 'firstDue', 'end'],
  );
  return AfterCompletionSchedule(
    every: AfterCompletionSchedule._read_every(json['every']),
    unit: AfterCompletionSchedule._read_unit(json['unit']),
    firstDue: json['firstDue'] as String,
    end: json['end'] as String?,
  );
}

Map<String, dynamic> _$AfterCompletionScheduleToJson(
  AfterCompletionSchedule instance,
) => <String, dynamic>{
  'every': AfterCompletionSchedule._write_every(instance.every),
  'unit': ?AfterCompletionSchedule._write_unit(instance.unit),
  'firstDue': instance.firstDue,
  'end': ?instance.end,
};
