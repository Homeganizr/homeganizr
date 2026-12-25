// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'health.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Health _$HealthFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['status', 'version', 'minimum_app_version'],
    disallowNullValues: const ['status', 'version', 'minimum_app_version'],
  );
  return Health(
    status: Health._read_status(json['status']),
    version: json['version'] as String,
    minimumAppVersion: json['minimum_app_version'] as String,
    additionalProperties: Health._extras(json, 'additionalProperties') == null
        ? const {}
        : Health._readExtras(Health._extras(json, 'additionalProperties')),
  );
}

Map<String, dynamic> _$HealthToJson(Health instance) => <String, dynamic>{
  'status': ?Health._write_status(instance.status),
  'version': instance.version,
  'minimum_app_version': instance.minimumAppVersion,
};
