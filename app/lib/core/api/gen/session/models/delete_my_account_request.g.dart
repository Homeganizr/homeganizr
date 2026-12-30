// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'delete_my_account_request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

DeleteMyAccountRequest _$DeleteMyAccountRequestFromJson(
  Map<String, dynamic> json,
) {
  $checkKeys(
    json,
    allowedKeys: const ['password'],
    requiredKeys: const ['password'],
  );
  return DeleteMyAccountRequest(
    password: DeleteMyAccountRequest._read_password(json['password']),
  );
}

Map<String, dynamic> _$DeleteMyAccountRequestToJson(
  DeleteMyAccountRequest instance,
) => <String, dynamic>{
  'password': DeleteMyAccountRequest._write_password(instance.password),
};
