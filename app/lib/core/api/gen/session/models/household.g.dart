// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'household.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Household _$HouseholdFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['id', 'time_zone'],
    disallowNullValues: const ['id', 'time_zone'],
  );
  return Household(
    id: json['id'] as String,
    timeZone: json['time_zone'] as String,
    additionalProperties:
        Household._extras(json, 'additionalProperties') == null
        ? const {}
        : Household._readExtras(
            Household._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$HouseholdToJson(Household instance) => <String, dynamic>{
  'id': instance.id,
  'time_zone': instance.timeZone,
};
