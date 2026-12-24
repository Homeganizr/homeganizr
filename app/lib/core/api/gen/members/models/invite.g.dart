// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'invite.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Invite _$InviteFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const [
      'id',
      'name',
      'email',
      'expires_at',
      'delivery_failed',
    ],
    disallowNullValues: const [
      'id',
      'name',
      'email',
      'expires_at',
      'delivery_failed',
    ],
  );
  return Invite(
    id: json['id'] as String,
    name: json['name'] as String,
    email: json['email'] as String,
    expiresAt: Invite._read_expiresAt(json['expires_at']),
    deliveryFailed: json['delivery_failed'] as bool,
    additionalProperties: Invite._extras(json, 'additionalProperties') == null
        ? const {}
        : Invite._readExtras(Invite._extras(json, 'additionalProperties')),
  );
}

Map<String, dynamic> _$InviteToJson(Invite instance) => <String, dynamic>{
  'id': instance.id,
  'name': instance.name,
  'email': instance.email,
  'expires_at': ?Invite._write_expiresAt(instance.expiresAt),
  'delivery_failed': instance.deliveryFailed,
};
