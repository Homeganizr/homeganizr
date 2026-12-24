// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'task_completion.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

TaskCompletion _$TaskCompletionFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['date'],
    disallowNullValues: const ['date', 'member_id'],
  );
  return TaskCompletion(
    date: json['date'] as String,
    memberId: json['member_id'] as String?,
    additionalProperties:
        TaskCompletion._extras(json, 'additionalProperties') == null
        ? const {}
        : TaskCompletion._readExtras(
            TaskCompletion._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$TaskCompletionToJson(TaskCompletion instance) =>
    <String, dynamic>{'date': instance.date, 'member_id': ?instance.memberId};
