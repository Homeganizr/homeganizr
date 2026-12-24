// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'household_member.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

HouseholdMember _$HouseholdMemberFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['id', 'name', 'colour'],
    disallowNullValues: const ['id', 'name', 'colour'],
  );
  return HouseholdMember(
    id: json['id'] as String,
    name: json['name'] as String,
    colour: HouseholdMember._read_colour(json['colour']),
    additionalProperties:
        HouseholdMember._extras(json, 'additionalProperties') == null
        ? const {}
        : HouseholdMember._readExtras(
            HouseholdMember._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$HouseholdMemberToJson(HouseholdMember instance) =>
    <String, dynamic>{
      'id': instance.id,
      'name': instance.name,
      'colour': ?HouseholdMember._write_colour(instance.colour),
    };
