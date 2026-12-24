// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'device.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Device _$DeviceFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const [
      'id',
      'browser',
      'system',
      'current',
      'signed_in',
      'last_used_at',
    ],
    disallowNullValues: const [
      'id',
      'browser',
      'system',
      'current',
      'signed_in',
      'last_used_at',
    ],
  );
  return Device(
    id: json['id'] as String,
    browser: Device._read_browser(json['browser']),
    system: Device._read_system(json['system']),
    current: json['current'] as bool,
    signedIn: json['signed_in'] as bool,
    lastUsedAt: Device._read_lastUsedAt(json['last_used_at']),
    additionalProperties: Device._extras(json, 'additionalProperties') == null
        ? const {}
        : Device._readExtras(Device._extras(json, 'additionalProperties')),
  );
}

Map<String, dynamic> _$DeviceToJson(Device instance) => <String, dynamic>{
  'id': instance.id,
  'browser': ?Device._write_browser(instance.browser),
  'system': ?Device._write_system(instance.system),
  'current': instance.current,
  'signed_in': instance.signedIn,
  'last_used_at': ?Device._write_lastUsedAt(instance.lastUsedAt),
};
