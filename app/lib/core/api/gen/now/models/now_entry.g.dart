// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'now_entry.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

NowEntry _$NowEntryFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['occurrence_id', 'task_id', 'title', 'schedule'],
    disallowNullValues: const [
      'occurrence_id',
      'task_id',
      'title',
      'schedule',
      'date',
      'assignee',
      'room',
      'place',
    ],
  );
  return NowEntry(
    occurrenceId: json['occurrence_id'] as String,
    taskId: json['task_id'] as String,
    title: json['title'] as String,
    schedule: TaskSchedule.fromJson(json['schedule'] as Map<String, dynamic>),
    date: json['date'] as String?,
    timeOfDay: !json.containsKey('time_of_day')
        ? null
        : NowEntry._read_timeOfDay(json['time_of_day']),
    assignee: json['assignee'] == null
        ? null
        : HouseholdMember.fromJson(json['assignee'] as Map<String, dynamic>),
    room: json['room'] == null
        ? null
        : Room.fromJson(json['room'] as Map<String, dynamic>),
    place: json['place'] == null
        ? null
        : TaskPlace.fromJson(json['place'] as Map<String, dynamic>),
    additionalProperties: NowEntry._extras(json, 'additionalProperties') == null
        ? const {}
        : NowEntry._readExtras(NowEntry._extras(json, 'additionalProperties')),
  );
}

Map<String, dynamic> _$NowEntryToJson(NowEntry instance) => <String, dynamic>{
  'occurrence_id': instance.occurrenceId,
  'task_id': instance.taskId,
  'title': instance.title,
  'schedule': instance.schedule.toJson(),
  'date': ?instance.date,
  if (instance.timeOfDay case final $value?)
    'time_of_day': NowEntry._write_timeOfDay($value),
  'assignee': ?instance.assignee?.toJson(),
  'room': ?instance.room?.toJson(),
  'place': ?instance.place?.toJson(),
};
