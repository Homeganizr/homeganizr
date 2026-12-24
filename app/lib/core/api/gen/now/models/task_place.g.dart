// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'task_place.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

TaskPlace _$TaskPlaceFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['id', 'name'],
    disallowNullValues: const ['id', 'name'],
  );
  return TaskPlace(
    id: json['id'] as String,
    name: json['name'] as String,
    additionalProperties:
        TaskPlace._extras(json, 'additionalProperties') == null
        ? const {}
        : TaskPlace._readExtras(
            TaskPlace._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$TaskPlaceToJson(TaskPlace instance) => <String, dynamic>{
  'id': instance.id,
  'name': instance.name,
};
