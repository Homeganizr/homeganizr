// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'task.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Task _$TaskFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const [
      'id',
      'title',
      'schedule',
      'miss_policy',
      'paused',
      'places',
      'steps',
      'items',
    ],
    disallowNullValues: const [
      'id',
      'title',
      'notes',
      'schedule',
      'miss_policy',
      'paused',
      'open_occurrence_id',
      'assignee_id',
      'places',
      'steps',
      'items',
    ],
  );
  return Task(
    id: json['id'] as String,
    title: json['title'] as String,
    notes: json['notes'] as String?,
    schedule: TaskSchedule.fromJson(json['schedule'] as Map<String, dynamic>),
    timeOfDay: !json.containsKey('time_of_day')
        ? null
        : Task._read_timeOfDay(json['time_of_day']),
    missPolicy: Task._read_missPolicy(json['miss_policy']),
    paused: json['paused'] as bool,
    openOccurrenceId: json['open_occurrence_id'] as String?,
    assigneeId: json['assignee_id'] as String?,
    places: (json['places'] as List<dynamic>)
        .map((e) => TaskPlace.fromJson(e as Map<String, dynamic>))
        .toList(),
    steps: (json['steps'] as List<dynamic>)
        .map((e) => TaskStep.fromJson(e as Map<String, dynamic>))
        .toList(),
    items: (json['items'] as List<dynamic>)
        .map((e) => LocatedItem.fromJson(e as Map<String, dynamic>))
        .toList(),
    additionalProperties: Task._extras(json, 'additionalProperties') == null
        ? const {}
        : Task._readExtras(Task._extras(json, 'additionalProperties')),
  );
}

Map<String, dynamic> _$TaskToJson(Task instance) => <String, dynamic>{
  'id': instance.id,
  'title': instance.title,
  'notes': ?instance.notes,
  'schedule': instance.schedule.toJson(),
  if (instance.timeOfDay case final $value?)
    'time_of_day': Task._write_timeOfDay($value),
  'miss_policy': ?Task._write_missPolicy(instance.missPolicy),
  'paused': instance.paused,
  'open_occurrence_id': ?instance.openOccurrenceId,
  'assignee_id': ?instance.assigneeId,
  'places': instance.places.map((e) => e.toJson()).toList(),
  'steps': instance.steps.map((e) => e.toJson()).toList(),
  'items': instance.items.map((e) => e.toJson()).toList(),
};
