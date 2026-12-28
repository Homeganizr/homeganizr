// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'running_task.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

RunningTask _$RunningTaskFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['id', 'title', 'schedule', 'places', 'steps', 'next'],
    disallowNullValues: const [
      'id',
      'title',
      'schedule',
      'assignee',
      'places',
      'steps',
      'next',
      'next_date',
    ],
  );
  return RunningTask(
    id: json['id'] as String,
    title: json['title'] as String,
    schedule: TaskSchedule.fromJson(json['schedule'] as Map<String, dynamic>),
    timeOfDay: !json.containsKey('time_of_day')
        ? null
        : RunningTask._read_timeOfDay(json['time_of_day']),
    assignee: json['assignee'] == null
        ? null
        : HouseholdMember.fromJson(json['assignee'] as Map<String, dynamic>),
    places: (json['places'] as List<dynamic>)
        .map((e) => TaskPlace.fromJson(e as Map<String, dynamic>))
        .toList(),
    steps: (json['steps'] as List<dynamic>)
        .map((e) => TaskStep.fromJson(e as Map<String, dynamic>))
        .toList(),
    next: RunningTask._read_next(json['next']),
    nextDate: json['next_date'] as String?,
    additionalProperties:
        RunningTask._extras(json, 'additionalProperties') == null
        ? const {}
        : RunningTask._readExtras(
            RunningTask._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$RunningTaskToJson(RunningTask instance) =>
    <String, dynamic>{
      'id': instance.id,
      'title': instance.title,
      'schedule': instance.schedule.toJson(),
      if (instance.timeOfDay case final $value?)
        'time_of_day': RunningTask._write_timeOfDay($value),
      'assignee': ?instance.assignee?.toJson(),
      'places': instance.places.map((e) => e.toJson()).toList(),
      'steps': instance.steps.map((e) => e.toJson()).toList(),
      'next': ?RunningTask._write_next(instance.next),
      'next_date': ?instance.nextDate,
    };
