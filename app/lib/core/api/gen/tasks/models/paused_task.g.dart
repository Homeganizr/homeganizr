// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'paused_task.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

PausedTask _$PausedTaskFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['id', 'title', 'schedule', 'places', 'steps'],
    disallowNullValues: const [
      'id',
      'title',
      'schedule',
      'assignee',
      'places',
      'steps',
    ],
  );
  return PausedTask(
    id: json['id'] as String,
    title: json['title'] as String,
    schedule: TaskSchedule.fromJson(json['schedule'] as Map<String, dynamic>),
    assignee: json['assignee'] == null
        ? null
        : HouseholdMember.fromJson(json['assignee'] as Map<String, dynamic>),
    places: (json['places'] as List<dynamic>)
        .map((e) => TaskPlace.fromJson(e as Map<String, dynamic>))
        .toList(),
    steps: (json['steps'] as List<dynamic>)
        .map((e) => TaskStep.fromJson(e as Map<String, dynamic>))
        .toList(),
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
      'places': instance.places.map((e) => e.toJson()).toList(),
      'steps': instance.steps.map((e) => e.toJson()).toList(),
    };
