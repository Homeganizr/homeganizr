// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'upcoming_task.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

UpcomingTask _$UpcomingTaskFromJson(Map<String, dynamic> json) {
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
  return UpcomingTask(
    id: json['id'] as String,
    title: json['title'] as String,
    schedule: TaskSchedule.fromJson(json['schedule'] as Map<String, dynamic>),
    timeOfDay: !json.containsKey('time_of_day')
        ? null
        : UpcomingTask._read_timeOfDay(json['time_of_day']),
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
        UpcomingTask._extras(json, 'additionalProperties') == null
        ? const {}
        : UpcomingTask._readExtras(
            UpcomingTask._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$UpcomingTaskToJson(UpcomingTask instance) =>
    <String, dynamic>{
      'id': instance.id,
      'title': instance.title,
      'schedule': instance.schedule.toJson(),
      if (instance.timeOfDay case final $value?)
        'time_of_day': UpcomingTask._write_timeOfDay($value),
      'assignee': ?instance.assignee?.toJson(),
      'places': instance.places.map((e) => e.toJson()).toList(),
      'steps': instance.steps.map((e) => e.toJson()).toList(),
    };
