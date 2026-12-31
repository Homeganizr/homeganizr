// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'second_step.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SecondStep _$SecondStepFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['code', 'message', 'proof', 'expires_at'],
    disallowNullValues: const ['code', 'message', 'proof', 'expires_at'],
  );
  return SecondStep(
    code: SecondStep._read_code(json['code']),
    message: json['message'] as String,
    proof: json['proof'] as String,
    expiresAt: SecondStep._read_expiresAt(json['expires_at']),
    additionalProperties:
        SecondStep._extras(json, 'additionalProperties') == null
        ? const {}
        : SecondStep._readExtras(
            SecondStep._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$SecondStepToJson(SecondStep instance) =>
    <String, dynamic>{
      'code': ?SecondStep._write_code(instance.code),
      'message': instance.message,
      'proof': instance.proof,
      'expires_at': ?SecondStep._write_expiresAt(instance.expiresAt),
    };
