// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'email_confirmation.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

EmailConfirmation _$EmailConfirmationFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    allowedKeys: const ['token', 'password'],
    requiredKeys: const ['token', 'password'],
    disallowNullValues: const ['token'],
  );
  return EmailConfirmation(
    token: json['token'] as String,
    password: EmailConfirmation._read_password(json['password']),
  );
}

Map<String, dynamic> _$EmailConfirmationToJson(EmailConfirmation instance) =>
    <String, dynamic>{
      'token': instance.token,
      'password': EmailConfirmation._write_password(instance.password),
    };
