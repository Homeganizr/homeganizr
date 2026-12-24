// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'create_invite_request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

CreateInviteRequest _$CreateInviteRequestFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    allowedKeys: const ['password', 'name', 'email'],
    requiredKeys: const ['password', 'name', 'email'],
    disallowNullValues: const ['name', 'email'],
  );
  return CreateInviteRequest(
    password: CreateInviteRequest._read_password(json['password']),
    name: json['name'] as String,
    email: json['email'] as String,
  );
}

Map<String, dynamic> _$CreateInviteRequestToJson(
  CreateInviteRequest instance,
) => <String, dynamic>{
  'password': CreateInviteRequest._write_password(instance.password),
  'name': instance.name,
  'email': instance.email,
};
