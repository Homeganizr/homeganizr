// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'task_step_input.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

TaskStepInput _$TaskStepInputFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    allowedKeys: const ['id', 'text'],
    requiredKeys: const ['text'],
    disallowNullValues: const ['id'],
  );
  return TaskStepInput(
    id: json['id'] as String?,
    text: TaskStepInput._read_text(json['text']),
  );
}

Map<String, dynamic> _$TaskStepInputToJson(TaskStepInput instance) =>
    <String, dynamic>{
      'id': ?instance.id,
      'text': TaskStepInput._write_text(instance.text),
    };
