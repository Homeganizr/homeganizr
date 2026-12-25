// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'task_detail.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

TaskDetail _$TaskDetailFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const [
      'id',
      'title',
      'schedule',
      'miss_policy',
      'paused',
      'items',
      'done_before',
    ],
    disallowNullValues: const [
      'id',
      'title',
      'notes',
      'schedule',
      'miss_policy',
      'paused',
      'assignee_id',
      'place_id',
      'room_id',
      'items',
      'done_before',
    ],
  );
  return TaskDetail(
    id: json['id'] as String,
    title: json['title'] as String,
    notes: json['notes'] as String?,
    schedule: TaskSchedule.fromJson(json['schedule'] as Map<String, dynamic>),
    timeOfDay: !json.containsKey('time_of_day')
        ? null
        : TaskDetail._read_timeOfDay(json['time_of_day']),
    missPolicy: TaskDetail._read_missPolicy(json['miss_policy']),
    paused: json['paused'] as bool,
    assigneeId: json['assignee_id'] as String?,
    placeId: json['place_id'] as String?,
    roomId: json['room_id'] as String?,
    items: (json['items'] as List<dynamic>)
        .map((e) => LocatedItem.fromJson(e as Map<String, dynamic>))
        .toList(),
    doneBefore: (json['done_before'] as List<dynamic>)
        .map((e) => TaskCompletion.fromJson(e as Map<String, dynamic>))
        .toList(),
    additionalProperties:
        TaskDetail._extras(json, 'additionalProperties') == null
        ? const {}
        : TaskDetail._readExtras(
            TaskDetail._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$TaskDetailToJson(TaskDetail instance) =>
    <String, dynamic>{
      'id': instance.id,
      'title': instance.title,
      'notes': ?instance.notes,
      'schedule': instance.schedule.toJson(),
      if (instance.timeOfDay case final $value?)
        'time_of_day': TaskDetail._write_timeOfDay($value),
      'miss_policy': ?TaskDetail._write_missPolicy(instance.missPolicy),
      'paused': instance.paused,
      'assignee_id': ?instance.assigneeId,
      'place_id': ?instance.placeId,
      'room_id': ?instance.roomId,
      'items': instance.items.map((e) => e.toJson()).toList(),
      'done_before': instance.doneBefore.map((e) => e.toJson()).toList(),
    };
