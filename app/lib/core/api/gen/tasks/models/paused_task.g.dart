// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'paused_task.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

PausedTask _$PausedTaskFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['id', 'title', 'schedule'],
    disallowNullValues: const [
      'id',
      'title',
      'schedule',
      'assignee',
      'room',
      'place',
    ],
  );
  return PausedTask(
    id: json['id'] as String,
    title: json['title'] as String,
    schedule: TaskSchedule.fromJson(json['schedule'] as Map<String, dynamic>),
    assignee: json['assignee'] == null
        ? null
        : HouseholdMember.fromJson(json['assignee'] as Map<String, dynamic>),
    room: json['room'] == null
        ? null
        : Room.fromJson(json['room'] as Map<String, dynamic>),
    place: json['place'] == null
        ? null
        : TaskPlace.fromJson(json['place'] as Map<String, dynamic>),
    additionalProperties:
        PausedTask._extras(json, 'additionalProperties') == null
        ? const {}
        : PausedTask._readExtras(
            PausedTask._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$PausedTaskToJson(PausedTask instance) =>
    <String, dynamic>{
      'id': instance.id,
      'title': instance.title,
      'schedule': instance.schedule.toJson(),
      'assignee': ?instance.assignee?.toJson(),
      'room': ?instance.room?.toJson(),
      'place': ?instance.place?.toJson(),
    };
