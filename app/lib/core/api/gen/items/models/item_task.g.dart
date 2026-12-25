// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'item_task.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ItemTask _$ItemTaskFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['id', 'title', 'paused'],
    disallowNullValues: const ['id', 'title', 'paused', 'next', 'next_date'],
  );
  return ItemTask(
    id: json['id'] as String,
    title: json['title'] as String,
    paused: json['paused'] as bool,
    next: ItemTask._read_next(json['next']),
    nextDate: json['next_date'] as String?,
    additionalProperties: ItemTask._extras(json, 'additionalProperties') == null
        ? const {}
        : ItemTask._readExtras(ItemTask._extras(json, 'additionalProperties')),
  );
}

Map<String, dynamic> _$ItemTaskToJson(ItemTask instance) => <String, dynamic>{
  'id': instance.id,
  'title': instance.title,
  'paused': instance.paused,
  'next': ?ItemTask._write_next(instance.next),
  'next_date': ?instance.nextDate,
};
