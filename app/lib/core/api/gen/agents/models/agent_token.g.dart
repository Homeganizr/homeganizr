// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'agent_token.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

AgentToken _$AgentTokenFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const [
      'id',
      'name',
      'access',
      'tools',
      'state',
      'created_at',
      'expires_at',
    ],
    disallowNullValues: const [
      'id',
      'name',
      'access',
      'tools',
      'state',
      'created_at',
      'expires_at',
      'last_used_at',
      'revoked_at',
    ],
  );
  return AgentToken(
    id: json['id'] as String,
    name: json['name'] as String,
    access: AgentToken._read_access(json['access']),
    tools: (json['tools'] as List<dynamic>).map((e) => e as String).toList(),
    state: AgentToken._read_state(json['state']),
    createdAt: AgentToken._read_createdAt(json['created_at']),
    expiresAt: AgentToken._read_expiresAt(json['expires_at']),
    lastUsedAt: AgentToken._read_lastUsedAt(json['last_used_at']),
    revokedAt: AgentToken._read_revokedAt(json['revoked_at']),
    additionalProperties:
        AgentToken._extras(json, 'additionalProperties') == null
        ? const {}
        : AgentToken._readExtras(
            AgentToken._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$AgentTokenToJson(AgentToken instance) =>
    <String, dynamic>{
      'id': instance.id,
      'name': instance.name,
      'access': ?AgentToken._write_access(instance.access),
      'tools': instance.tools,
      'state': ?AgentToken._write_state(instance.state),
      'created_at': ?AgentToken._write_createdAt(instance.createdAt),
      'expires_at': ?AgentToken._write_expiresAt(instance.expiresAt),
      'last_used_at': ?AgentToken._write_lastUsedAt(instance.lastUsedAt),
      'revoked_at': ?AgentToken._write_revokedAt(instance.revokedAt),
    };
