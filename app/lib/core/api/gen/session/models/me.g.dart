// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'me.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Me _$MeFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['version', 'member', 'household'],
    disallowNullValues: const ['version', 'member', 'household'],
  );
  return Me(
    version: Me._read_version(json['version']),
    member: Member.fromJson(json['member'] as Map<String, dynamic>),
    household: Household.fromJson(json['household'] as Map<String, dynamic>),
    additionalProperties: Me._extras(json, 'additionalProperties') == null
        ? const {}
        : Me._readExtras(Me._extras(json, 'additionalProperties')),
  );
}

Map<String, dynamic> _$MeToJson(Me instance) => <String, dynamic>{
  'version': ?Me._write_version(instance.version),
  'member': instance.member.toJson(),
  'household': instance.household.toJson(),
};
