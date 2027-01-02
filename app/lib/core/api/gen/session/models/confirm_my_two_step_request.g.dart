// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'confirm_my_two_step_request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ConfirmMyTwoStepRequest _$ConfirmMyTwoStepRequestFromJson(
  Map<String, dynamic> json,
) {
  $checkKeys(json, requiredKeys: const ['code']);
  return ConfirmMyTwoStepRequest(
    code: ConfirmMyTwoStepRequest._read_code(json['code']),
  );
}

Map<String, dynamic> _$ConfirmMyTwoStepRequestToJson(
  ConfirmMyTwoStepRequest instance,
) => <String, dynamic>{
  'code': ConfirmMyTwoStepRequest._write_code(instance.code),
};
