// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'update_my_profile_request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

UpdateMyProfileRequest _$UpdateMyProfileRequestFromJson(
  Map<String, dynamic> json,
) {
  $checkKeys(
    json,
    allowedKeys: const ['name', 'colour'],
    disallowNullValues: const ['name', 'colour'],
  );
  return UpdateMyProfileRequest(
    name: json['name'] as String?,
    colour: UpdateMyProfileRequest._read_colour(json['colour']),
  );
}

Map<String, dynamic> _$UpdateMyProfileRequestToJson(
  UpdateMyProfileRequest instance,
) => <String, dynamic>{
  'name': ?instance.name,
  'colour': ?UpdateMyProfileRequest._write_colour(instance.colour),
};
