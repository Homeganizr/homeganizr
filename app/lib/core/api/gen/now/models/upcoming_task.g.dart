// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'upcoming_task.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

UpcomingTask _$UpcomingTaskFromJson(Map<String, dynamic> json) {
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
    room: json['room'] == null
        ? null
        : Room.fromJson(json['room'] as Map<String, dynamic>),
    place: json['place'] == null
        ? null
        : TaskPlace.fromJson(json['place'] as Map<String, dynamic>),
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
      'room': ?instance.room?.toJson(),
      'place': ?instance.place?.toJson(),
    };
