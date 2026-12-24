// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'upcoming_entry.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

UpcomingEntry _$UpcomingEntryFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['task_id', 'actionable', 'deadline'],
    disallowNullValues: const [
      'task_id',
      'occurrence_id',
      'actionable',
      'deadline',
    ],
  );
  return UpcomingEntry(
    taskId: json['task_id'] as String,
    occurrenceId: json['occurrence_id'] as String?,
    actionable: json['actionable'] as bool,
    deadline: json['deadline'] as bool,
    additionalProperties:
        UpcomingEntry._extras(json, 'additionalProperties') == null
        ? const {}
        : UpcomingEntry._readExtras(
            UpcomingEntry._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$UpcomingEntryToJson(UpcomingEntry instance) =>
    <String, dynamic>{
      'task_id': instance.taskId,
      'occurrence_id': ?instance.occurrenceId,
      'actionable': instance.actionable,
      'deadline': instance.deadline,
    };
