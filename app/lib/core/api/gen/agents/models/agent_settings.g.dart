// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'agent_settings.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

AgentSettings _$AgentSettingsFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['enabled', 'version', 'disabled_tools', 'tools'],
    disallowNullValues: const ['enabled', 'version', 'disabled_tools', 'tools'],
  );
  return AgentSettings(
    enabled: json['enabled'] as bool,
    version: AgentSettings._read_version(json['version']),
    disabledTools: AgentSettings._read_disabledTools(json['disabled_tools']),
    tools: (json['tools'] as List<dynamic>)
        .map((e) => AgentTool.fromJson(e as Map<String, dynamic>))
        .toList(),
    additionalProperties:
        AgentSettings._extras(json, 'additionalProperties') == null
        ? const {}
        : AgentSettings._readExtras(
            AgentSettings._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$AgentSettingsToJson(
  AgentSettings instance,
) => <String, dynamic>{
  'enabled': instance.enabled,
  'version': ?AgentSettings._write_version(instance.version),
  'disabled_tools': ?AgentSettings._write_disabledTools(instance.disabledTools),
  'tools': instance.tools.map((e) => e.toJson()).toList(),
};
