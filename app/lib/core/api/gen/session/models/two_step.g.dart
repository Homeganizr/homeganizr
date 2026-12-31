// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'two_step.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

TwoStep _$TwoStepFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['enabled'],
    disallowNullValues: const ['enabled', 'recovery_codes_left'],
  );
  return TwoStep(
    enabled: json['enabled'] as bool,
    recoveryCodesLeft: TwoStep._read_recoveryCodesLeft(
      json['recovery_codes_left'],
    ),
    additionalProperties: TwoStep._extras(json, 'additionalProperties') == null
        ? const {}
        : TwoStep._readExtras(TwoStep._extras(json, 'additionalProperties')),
  );
}

Map<String, dynamic> _$TwoStepToJson(TwoStep instance) => <String, dynamic>{
  'enabled': instance.enabled,
  'recovery_codes_left': ?TwoStep._write_recoveryCodesLeft(
    instance.recoveryCodesLeft,
  ),
};
