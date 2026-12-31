// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'two_step_setup.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

TwoStepSetup _$TwoStepSetupFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['secret', 'uri', 'expires_at'],
    disallowNullValues: const ['secret', 'uri', 'expires_at'],
  );
  return TwoStepSetup(
    secret: json['secret'] as String,
    uri: json['uri'] as String,
    expiresAt: TwoStepSetup._read_expiresAt(json['expires_at']),
    additionalProperties:
        TwoStepSetup._extras(json, 'additionalProperties') == null
        ? const {}
        : TwoStepSetup._readExtras(
            TwoStepSetup._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$TwoStepSetupToJson(TwoStepSetup instance) =>
    <String, dynamic>{
      'secret': instance.secret,
      'uri': instance.uri,
      'expires_at': ?TwoStepSetup._write_expiresAt(instance.expiresAt),
    };
