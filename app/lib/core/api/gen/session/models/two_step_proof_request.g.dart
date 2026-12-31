// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'two_step_proof_request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

TwoStepProofRequest _$TwoStepProofRequestFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    allowedKeys: const ['password', 'code'],
    requiredKeys: const ['password', 'code'],
  );
  return TwoStepProofRequest(
    password: TwoStepProofRequest._read_password(json['password']),
    code: TwoStepProofRequest._read_code(json['code']),
  );
}

Map<String, dynamic> _$TwoStepProofRequestToJson(
  TwoStepProofRequest instance,
) => <String, dynamic>{
  'password': TwoStepProofRequest._write_password(instance.password),
  'code': TwoStepProofRequest._write_code(instance.code),
};
