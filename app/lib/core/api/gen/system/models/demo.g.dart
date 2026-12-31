// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'demo.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Demo _$DemoFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['kind', 'resets_at'],
    disallowNullValues: const ['kind', 'resets_at', 'sign_in'],
  );
  return Demo(
    kind: Demo._read_kind(json['kind']),
    resetsAt: Demo._read_resetsAt(json['resets_at']),
    signIn: json['sign_in'] == null
        ? null
        : DemoSignIn.fromJson(json['sign_in'] as Map<String, dynamic>),
    additionalProperties: Demo._extras(json, 'additionalProperties') == null
        ? const {}
        : Demo._readExtras(Demo._extras(json, 'additionalProperties')),
  );
}

Map<String, dynamic> _$DemoToJson(Demo instance) => <String, dynamic>{
  'kind': ?Demo._write_kind(instance.kind),
  'resets_at': ?Demo._write_resetsAt(instance.resetsAt),
  'sign_in': ?instance.signIn?.toJson(),
};
