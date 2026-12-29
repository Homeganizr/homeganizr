// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'email_confirmation.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

EmailConfirmation _$EmailConfirmationFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    allowedKeys: const ['token'],
    requiredKeys: const ['token'],
    disallowNullValues: const ['token'],
  );
  return EmailConfirmation(token: json['token'] as String);
}

Map<String, dynamic> _$EmailConfirmationToJson(EmailConfirmation instance) =>
    <String, dynamic>{'token': instance.token};
