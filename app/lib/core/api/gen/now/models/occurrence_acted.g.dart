// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'occurrence_acted.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

OccurrenceActed _$OccurrenceActedFromJson(Map<String, dynamic> json) {
  $checkKeys(json, disallowNullValues: const ['next_date']);
  return OccurrenceActed(
    nextDate: json['next_date'] as String?,
    additionalProperties:
        OccurrenceActed._extras(json, 'additionalProperties') == null
        ? const {}
        : OccurrenceActed._readExtras(
            OccurrenceActed._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$OccurrenceActedToJson(OccurrenceActed instance) =>
    <String, dynamic>{'next_date': ?instance.nextDate};
