// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'email_change.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

EmailChange _$EmailChangeFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['email', 'expires_at'],
    disallowNullValues: const ['email', 'expires_at'],
  );
  return EmailChange(
    email: json['email'] as String,
    expiresAt: EmailChange._read_expiresAt(json['expires_at']),
    additionalProperties:
        EmailChange._extras(json, 'additionalProperties') == null
        ? const {}
        : EmailChange._readExtras(
            EmailChange._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$EmailChangeToJson(EmailChange instance) =>
    <String, dynamic>{
      'email': instance.email,
      'expires_at': ?EmailChange._write_expiresAt(instance.expiresAt),
    };
