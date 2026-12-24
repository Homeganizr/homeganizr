// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'password_reset_completion.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

PasswordResetCompletion _$PasswordResetCompletionFromJson(
  Map<String, dynamic> json,
) {
  $checkKeys(
    json,
    allowedKeys: const ['token', 'password'],
    requiredKeys: const ['token', 'password'],
    disallowNullValues: const ['token', 'password'],
  );
  return PasswordResetCompletion(
    token: json['token'] as String,
    password: json['password'] as String,
  );
}

Map<String, dynamic> _$PasswordResetCompletionToJson(
  PasswordResetCompletion instance,
) => <String, dynamic>{'token': instance.token, 'password': instance.password};
