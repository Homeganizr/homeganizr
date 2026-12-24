// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'accept_invite_request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

AcceptInviteRequest _$AcceptInviteRequestFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    allowedKeys: const ['token', 'password'],
    requiredKeys: const ['token', 'password'],
    disallowNullValues: const ['token', 'password'],
  );
  return AcceptInviteRequest(
    token: json['token'] as String,
    password: json['password'] as String,
  );
}

Map<String, dynamic> _$AcceptInviteRequestToJson(
  AcceptInviteRequest instance,
) => <String, dynamic>{'token': instance.token, 'password': instance.password};
