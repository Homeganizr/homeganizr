// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'update_me_request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

UpdateMeRequest _$UpdateMeRequestFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    allowedKeys: const ['language', 'time_format'],
    disallowNullValues: const ['language', 'time_format'],
  );
  return UpdateMeRequest(
    language: UpdateMeRequest._read_language(json['language']),
    timeFormat: UpdateMeRequest._read_timeFormat(json['time_format']),
  );
}

Map<String, dynamic> _$UpdateMeRequestToJson(UpdateMeRequest instance) =>
    <String, dynamic>{
      'language': ?UpdateMeRequest._write_language(instance.language),
      'time_format': ?UpdateMeRequest._write_timeFormat(instance.timeFormat),
    };
