// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'listed_member.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ListedMember _$ListedMemberFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['id', 'name', 'colour', 'owner'],
    disallowNullValues: const [
      'id',
      'name',
      'colour',
      'owner',
      'two_step_sign_in',
    ],
  );
  return ListedMember(
    id: json['id'] as String,
    name: json['name'] as String,
    colour: ListedMember._read_colour(json['colour']),
    owner: json['owner'] as bool,
    twoStepSignIn: json['two_step_sign_in'] as bool?,
    additionalProperties:
        ListedMember._extras(json, 'additionalProperties') == null
        ? const {}
        : ListedMember._readExtras(
            ListedMember._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$ListedMemberToJson(ListedMember instance) =>
    <String, dynamic>{
      'id': instance.id,
      'name': instance.name,
      'colour': ?ListedMember._write_colour(instance.colour),
      'owner': instance.owner,
      'two_step_sign_in': ?instance.twoStepSignIn,
    };
