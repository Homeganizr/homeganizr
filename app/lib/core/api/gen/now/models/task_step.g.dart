// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'task_step.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

TaskStep _$TaskStepFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['id', 'text', 'ticked'],
    disallowNullValues: const ['id', 'text', 'ticked'],
  );
  return TaskStep(
    id: json['id'] as String,
    text: json['text'] as String,
    ticked: json['ticked'] as bool,
    additionalProperties: TaskStep._extras(json, 'additionalProperties') == null
        ? const {}
        : TaskStep._readExtras(TaskStep._extras(json, 'additionalProperties')),
  );
}

Map<String, dynamic> _$TaskStepToJson(TaskStep instance) => <String, dynamic>{
  'id': instance.id,
  'text': instance.text,
  'ticked': instance.ticked,
};
