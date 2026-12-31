// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'turn_off_member_two_step_request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

TurnOffMemberTwoStepRequest _$TurnOffMemberTwoStepRequestFromJson(
  Map<String, dynamic> json,
) {
  $checkKeys(
    json,
    allowedKeys: const ['password'],
    requiredKeys: const ['password'],
  );
  return TurnOffMemberTwoStepRequest(
    password: TurnOffMemberTwoStepRequest._read_password(json['password']),
  );
}

Map<String, dynamic> _$TurnOffMemberTwoStepRequestToJson(
  TurnOffMemberTwoStepRequest instance,
) => <String, dynamic>{
  'password': TurnOffMemberTwoStepRequest._write_password(instance.password),
};
