// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'schedule_preview.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SchedulePreview _$SchedulePreviewFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['sentence', 'nextDates'],
    disallowNullValues: const ['sentence', 'note', 'nextDates'],
  );
  return SchedulePreview(
    sentence: json['sentence'] as String,
    note: json['note'] as String?,
    nextDates: (json['nextDates'] as List<dynamic>)
        .map((e) => e as String)
        .toList(),
    additionalProperties:
        SchedulePreview._extras(json, 'additionalProperties') == null
        ? const {}
        : SchedulePreview._readExtras(
            SchedulePreview._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$SchedulePreviewToJson(SchedulePreview instance) =>
    <String, dynamic>{
      'sentence': instance.sentence,
      'note': ?instance.note,
      'nextDates': instance.nextDates,
    };
