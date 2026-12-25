// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'occurrence_acted.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

OccurrenceActed _$OccurrenceActedFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    disallowNullValues: const ['next_date', 'next_occurrence_id'],
  );
  return OccurrenceActed(
    nextDate: json['next_date'] as String?,
    nextOccurrenceId: json['next_occurrence_id'] as String?,
    additionalProperties:
        OccurrenceActed._extras(json, 'additionalProperties') == null
        ? const {}
        : OccurrenceActed._readExtras(
            OccurrenceActed._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$OccurrenceActedToJson(OccurrenceActed instance) =>
    <String, dynamic>{
      'next_date': ?instance.nextDate,
      'next_occurrence_id': ?instance.nextOccurrenceId,
    };
