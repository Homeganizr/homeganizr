// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'member.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Member _$MemberFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const [
      'id',
      'name',
      'email',
      'colour',
      'language',
      'time_format',
      'owner',
    ],
    disallowNullValues: const [
      'id',
      'name',
      'email',
      'colour',
      'language',
      'time_format',
      'chosen_time_format',
      'owner',
    ],
  );
  return Member(
    id: json['id'] as String,
    name: json['name'] as String,
    email: json['email'] as String,
    colour: Member._read_colour(json['colour']),
    language: Member._read_language(json['language']),
    timeFormat: Member._read_timeFormat(json['time_format']),
    chosenTimeFormat: Member._read_chosenTimeFormat(json['chosen_time_format']),
    owner: json['owner'] as bool,
    additionalProperties: Member._extras(json, 'additionalProperties') == null
        ? const {}
        : Member._readExtras(Member._extras(json, 'additionalProperties')),
  );
}

Map<String, dynamic> _$MemberToJson(Member instance) => <String, dynamic>{
  'id': instance.id,
  'name': instance.name,
  'email': instance.email,
  'colour': ?Member._write_colour(instance.colour),
  'language': ?Member._write_language(instance.language),
  'time_format': ?Member._write_timeFormat(instance.timeFormat),
  'chosen_time_format': ?Member._write_chosenTimeFormat(
    instance.chosenTimeFormat,
  ),
  'owner': instance.owner,
};
