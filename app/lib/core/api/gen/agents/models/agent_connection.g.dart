// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'agent_connection.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

AgentConnection _$AgentConnectionFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['id', 'name', 'access', 'created_at'],
    disallowNullValues: const [
      'id',
      'name',
      'site',
      'access',
      'created_at',
      'last_used_at',
    ],
  );
  return AgentConnection(
    id: json['id'] as String,
    name: json['name'] as String,
    site: json['site'] as String?,
    access: AgentConnection._read_access(json['access']),
    createdAt: AgentConnection._read_createdAt(json['created_at']),
    lastUsedAt: AgentConnection._read_lastUsedAt(json['last_used_at']),
    additionalProperties:
        AgentConnection._extras(json, 'additionalProperties') == null
        ? const {}
        : AgentConnection._readExtras(
            AgentConnection._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$AgentConnectionToJson(AgentConnection instance) =>
    <String, dynamic>{
      'id': instance.id,
      'name': instance.name,
      'site': ?instance.site,
      'access': ?AgentConnection._write_access(instance.access),
      'created_at': ?AgentConnection._write_createdAt(instance.createdAt),
      'last_used_at': ?AgentConnection._write_lastUsedAt(instance.lastUsedAt),
    };
