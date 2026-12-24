// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'upcoming_day.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

UpcomingDay _$UpcomingDayFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['date', 'entries'],
    disallowNullValues: const ['date', 'entries'],
  );
  return UpcomingDay(
    date: json['date'] as String,
    entries: (json['entries'] as List<dynamic>)
        .map((e) => UpcomingEntry.fromJson(e as Map<String, dynamic>))
        .toList(),
    additionalProperties:
        UpcomingDay._extras(json, 'additionalProperties') == null
        ? const {}
        : UpcomingDay._readExtras(
            UpcomingDay._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$UpcomingDayToJson(UpcomingDay instance) =>
    <String, dynamic>{
      'date': instance.date,
      'entries': instance.entries.map((e) => e.toJson()).toList(),
    };
