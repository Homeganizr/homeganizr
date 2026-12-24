// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'upcoming.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Upcoming _$UpcomingFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['today', 'from', 'to', 'tasks', 'days'],
    disallowNullValues: const ['today', 'from', 'to', 'tasks', 'days'],
  );
  return Upcoming(
    today: json['today'] as String,
    from: json['from'] as String,
    to: json['to'] as String,
    tasks: (json['tasks'] as List<dynamic>)
        .map((e) => UpcomingTask.fromJson(e as Map<String, dynamic>))
        .toList(),
    days: (json['days'] as List<dynamic>)
        .map((e) => UpcomingDay.fromJson(e as Map<String, dynamic>))
        .toList(),
    additionalProperties: Upcoming._extras(json, 'additionalProperties') == null
        ? const {}
        : Upcoming._readExtras(Upcoming._extras(json, 'additionalProperties')),
  );
}

Map<String, dynamic> _$UpcomingToJson(Upcoming instance) => <String, dynamic>{
  'today': instance.today,
  'from': instance.from,
  'to': instance.to,
  'tasks': instance.tasks.map((e) => e.toJson()).toList(),
  'days': instance.days.map((e) => e.toJson()).toList(),
};
