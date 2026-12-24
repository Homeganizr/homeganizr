// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'task_list.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

TaskList _$TaskListFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['today', 'running', 'paused'],
    disallowNullValues: const ['today', 'running', 'paused'],
  );
  return TaskList(
    today: json['today'] as String,
    running: (json['running'] as List<dynamic>)
        .map((e) => RunningTask.fromJson(e as Map<String, dynamic>))
        .toList(),
    paused: (json['paused'] as List<dynamic>)
        .map((e) => PausedTask.fromJson(e as Map<String, dynamic>))
        .toList(),
    additionalProperties: TaskList._extras(json, 'additionalProperties') == null
        ? const {}
        : TaskList._readExtras(TaskList._extras(json, 'additionalProperties')),
  );
}

Map<String, dynamic> _$TaskListToJson(TaskList instance) => <String, dynamic>{
  'today': instance.today,
  'running': instance.running.map((e) => e.toJson()).toList(),
  'paused': instance.paused.map((e) => e.toJson()).toList(),
};
