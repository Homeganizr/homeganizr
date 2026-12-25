// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'setup_request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SetupRequest _$SetupRequestFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    allowedKeys: const [
      'code',
      'name',
      'email',
      'password',
      'time_zone',
      'language',
    ],
    requiredKeys: const [
      'code',
      'name',
      'email',
      'password',
      'time_zone',
      'language',
    ],
    disallowNullValues: const [
      'code',
      'name',
      'email',
      'password',
      'time_zone',
      'language',
    ],
  );
  return SetupRequest(
    code: json['code'] as String,
    name: json['name'] as String,
    email: json['email'] as String,
    password: json['password'] as String,
    timeZone: json['time_zone'] as String,
    language: SetupRequest._read_language(json['language']),
  );
}

Map<String, dynamic> _$SetupRequestToJson(SetupRequest instance) =>
    <String, dynamic>{
      'code': instance.code,
      'name': instance.name,
      'email': instance.email,
      'password': instance.password,
      'time_zone': instance.timeZone,
      'language': ?SetupRequest._write_language(instance.language),
    };
