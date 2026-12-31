// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'complete_sign_in_request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

CompleteSignInRequest _$CompleteSignInRequestFromJson(
  Map<String, dynamic> json,
) {
  $checkKeys(
    json,
    allowedKeys: const ['proof', 'code'],
    requiredKeys: const ['proof', 'code'],
    disallowNullValues: const ['proof'],
  );
  return CompleteSignInRequest(
    proof: json['proof'] as String,
    code: CompleteSignInRequest._read_code(json['code']),
  );
}

Map<String, dynamic> _$CompleteSignInRequestToJson(
  CompleteSignInRequest instance,
) => <String, dynamic>{
  'proof': instance.proof,
  'code': CompleteSignInRequest._write_code(instance.code),
};
