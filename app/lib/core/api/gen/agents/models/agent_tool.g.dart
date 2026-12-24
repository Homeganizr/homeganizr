// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'agent_tool.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

AgentTool _$AgentToolFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['name', 'group', 'changes'],
    disallowNullValues: const ['name', 'group', 'changes'],
  );
  return AgentTool(
    name: json['name'] as String,
    group: AgentTool._read_group(json['group']),
    changes: json['changes'] as bool,
    additionalProperties:
        AgentTool._extras(json, 'additionalProperties') == null
        ? const {}
        : AgentTool._readExtras(
            AgentTool._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$AgentToolToJson(AgentTool instance) => <String, dynamic>{
  'name': instance.name,
  'group': ?AgentTool._write_group(instance.group),
  'changes': instance.changes,
};
