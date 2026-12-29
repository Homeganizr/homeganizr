// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'request_my_email_change_request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

RequestMyEmailChangeRequest _$RequestMyEmailChangeRequestFromJson(
  Map<String, dynamic> json,
) {
  $checkKeys(
    json,
    allowedKeys: const ['password', 'email'],
    requiredKeys: const ['password', 'email'],
    disallowNullValues: const ['email'],
  );
  return RequestMyEmailChangeRequest(
    password: RequestMyEmailChangeRequest._read_password(json['password']),
    email: json['email'] as String,
  );
}

Map<String, dynamic> _$RequestMyEmailChangeRequestToJson(
  RequestMyEmailChangeRequest instance,
) => <String, dynamic>{
  'password': RequestMyEmailChangeRequest._write_password(instance.password),
  'email': instance.email,
};
