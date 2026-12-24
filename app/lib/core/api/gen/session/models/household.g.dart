// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'household.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Household _$HouseholdFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['time_zone'],
    disallowNullValues: const ['time_zone'],
  );
  return Household(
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
  'time_zone': instance.timeZone,
};
