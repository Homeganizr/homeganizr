// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'change_my_password_request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ChangeMyPasswordRequest _$ChangeMyPasswordRequestFromJson(
  Map<String, dynamic> json,
) {
  $checkKeys(
    json,
    allowedKeys: const ['password', 'new_password'],
    requiredKeys: const ['password', 'new_password'],
    disallowNullValues: const ['new_password'],
  );
  return ChangeMyPasswordRequest(
    password: ChangeMyPasswordRequest._read_password(json['password']),
    newPassword: json['new_password'] as String,
  );
}

Map<String, dynamic> _$ChangeMyPasswordRequestToJson(
  ChangeMyPasswordRequest instance,
) => <String, dynamic>{
  'password': ChangeMyPasswordRequest._write_password(instance.password),
  'new_password': instance.newPassword,
};
