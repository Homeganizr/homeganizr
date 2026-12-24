// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'error2.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Error2 _$Error2FromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['code', 'message'],
    disallowNullValues: const ['code', 'message', 'field'],
  );
  return Error2(
    code: json['code'] as String,
    message: json['message'] as String,
    field: json['field'] as String?,
    additionalProperties: Error2._extras(json, 'additionalProperties') == null
        ? const {}
        : Error2._readExtras(Error2._extras(json, 'additionalProperties')),
  );
}

Map<String, dynamic> _$Error2ToJson(Error2 instance) => <String, dynamic>{
  'code': instance.code,
  'message': instance.message,
  'field': ?instance.field,
};
