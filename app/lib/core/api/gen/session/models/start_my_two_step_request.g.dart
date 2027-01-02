// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'start_my_two_step_request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

StartMyTwoStepRequest _$StartMyTwoStepRequestFromJson(
  Map<String, dynamic> json,
) {
  $checkKeys(json, requiredKeys: const ['password']);
  return StartMyTwoStepRequest(
    password: StartMyTwoStepRequest._read_password(json['password']),
  );
}

Map<String, dynamic> _$StartMyTwoStepRequestToJson(
  StartMyTwoStepRequest instance,
) => <String, dynamic>{
  'password': StartMyTwoStepRequest._write_password(instance.password),
};
