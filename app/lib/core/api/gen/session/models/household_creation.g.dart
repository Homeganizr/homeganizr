// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'household_creation.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

HouseholdCreation _$HouseholdCreationFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['open'],
    disallowNullValues: const ['open'],
  );
  return HouseholdCreation(
    open: json['open'] as bool,
    additionalProperties:
        HouseholdCreation._extras(json, 'additionalProperties') == null
        ? const {}
        : HouseholdCreation._readExtras(
            HouseholdCreation._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$HouseholdCreationToJson(HouseholdCreation instance) =>
    <String, dynamic>{'open': instance.open};
