// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'task_input.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

TaskInput _$TaskInputFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    allowedKeys: const [
      'title',
      'notes',
      'schedule',
      'time_of_day',
      'miss_policy',
      'assignee_id',
      'place_ids',
      'steps',
      'item_ids',
    ],
    requiredKeys: const ['title', 'schedule'],
    disallowNullValues: const [
      'schedule',
      'miss_policy',
      'assignee_id',
      'place_ids',
      'steps',
      'item_ids',
    ],
  );
  return TaskInput(
    title: TaskInput._read_title(json['title']),
    notes: !json.containsKey('notes')
        ? null
        : TaskInput._read_notes(json['notes']),
    schedule: Schedule.fromJson(json['schedule'] as Map<String, dynamic>),
    timeOfDay: !json.containsKey('time_of_day')
        ? null
        : TaskInput._read_timeOfDay(json['time_of_day']),
    missPolicy: TaskInput._read_missPolicy(json['miss_policy']),
    assigneeId: json['assignee_id'] as String?,
    placeIds: (json['place_ids'] as List<dynamic>?)
        ?.map((e) => e as String)
        .toList(),
    steps: (json['steps'] as List<dynamic>?)
        ?.map((e) => TaskStepInput.fromJson(e as Map<String, dynamic>))
        .toList(),
    itemIds: (json['item_ids'] as List<dynamic>?)
        ?.map((e) => e as String)
        .toList(),
  );
}

Map<String, dynamic> _$TaskInputToJson(TaskInput instance) => <String, dynamic>{
  'title': TaskInput._write_title(instance.title),
  if (instance.notes case final $value?)
    'notes': TaskInput._write_notes($value),
  'schedule': instance.schedule.toJson(),
  if (instance.timeOfDay case final $value?)
    'time_of_day': TaskInput._write_timeOfDay($value),
  'miss_policy': ?TaskInput._write_missPolicy(instance.missPolicy),
  'assignee_id': ?instance.assigneeId,
  'place_ids': ?instance.placeIds,
  'steps': ?instance.steps?.map((e) => e.toJson()).toList(),
  'item_ids': ?instance.itemIds,
};
