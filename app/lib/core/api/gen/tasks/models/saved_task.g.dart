// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'saved_task.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SavedTask _$SavedTaskFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const [
      'id',
      'title',
      'schedule',
      'miss_policy',
      'paused',
      'places',
      'items',
    ],
    disallowNullValues: const [
      'id',
      'title',
      'notes',
      'schedule',
      'miss_policy',
      'paused',
      'assignee_id',
      'places',
      'items',
      'shows_on_now_from',
    ],
  );
  return SavedTask(
    id: json['id'] as String,
    title: json['title'] as String,
    notes: json['notes'] as String?,
    schedule: TaskSchedule.fromJson(json['schedule'] as Map<String, dynamic>),
    timeOfDay: !json.containsKey('time_of_day')
        ? null
        : SavedTask._read_timeOfDay(json['time_of_day']),
    missPolicy: SavedTask._read_missPolicy(json['miss_policy']),
    paused: json['paused'] as bool,
    assigneeId: json['assignee_id'] as String?,
    places: (json['places'] as List<dynamic>)
        .map((e) => TaskPlace.fromJson(e as Map<String, dynamic>))
        .toList(),
    items: (json['items'] as List<dynamic>)
        .map((e) => LocatedItem.fromJson(e as Map<String, dynamic>))
        .toList(),
    showsOnNowFrom: json['shows_on_now_from'] as String?,
    additionalProperties:
        SavedTask._extras(json, 'additionalProperties') == null
        ? const {}
        : SavedTask._readExtras(
            SavedTask._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$SavedTaskToJson(SavedTask instance) => <String, dynamic>{
  'id': instance.id,
  'title': instance.title,
  'notes': ?instance.notes,
  'schedule': instance.schedule.toJson(),
  if (instance.timeOfDay case final $value?)
    'time_of_day': SavedTask._write_timeOfDay($value),
  'miss_policy': ?SavedTask._write_missPolicy(instance.missPolicy),
  'paused': instance.paused,
  'assignee_id': ?instance.assigneeId,
  'places': instance.places.map((e) => e.toJson()).toList(),
  'items': instance.items.map((e) => e.toJson()).toList(),
  'shows_on_now_from': ?instance.showsOnNowFrom,
};
