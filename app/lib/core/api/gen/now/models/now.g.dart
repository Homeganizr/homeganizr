// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'now.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Now _$NowFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['today', 'due_today', 'still_open', 'any_time'],
    disallowNullValues: const ['today', 'due_today', 'still_open', 'any_time'],
  );
  return Now(
    today: json['today'] as String,
    dueToday: (json['due_today'] as List<dynamic>)
        .map((e) => NowEntry.fromJson(e as Map<String, dynamic>))
        .toList(),
    stillOpen: (json['still_open'] as List<dynamic>)
        .map((e) => NowEntry.fromJson(e as Map<String, dynamic>))
        .toList(),
    anyTime: (json['any_time'] as List<dynamic>)
        .map((e) => NowEntry.fromJson(e as Map<String, dynamic>))
        .toList(),
    additionalProperties: Now._extras(json, 'additionalProperties') == null
        ? const {}
        : Now._readExtras(Now._extras(json, 'additionalProperties')),
  );
}

Map<String, dynamic> _$NowToJson(Now instance) => <String, dynamic>{
  'today': instance.today,
  'due_today': instance.dueToday.map((e) => e.toJson()).toList(),
  'still_open': instance.stillOpen.map((e) => e.toJson()).toList(),
  'any_time': instance.anyTime.map((e) => e.toJson()).toList(),
};
