// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'room.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Room _$RoomFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['id', 'name'],
    disallowNullValues: const ['id', 'name'],
  );
  return Room(
    id: json['id'] as String,
    name: json['name'] as String,
    additionalProperties: Room._extras(json, 'additionalProperties') == null
        ? const {}
        : Room._readExtras(Room._extras(json, 'additionalProperties')),
  );
}

Map<String, dynamic> _$RoomToJson(Room instance) => <String, dynamic>{
  'id': instance.id,
  'name': instance.name,
};
