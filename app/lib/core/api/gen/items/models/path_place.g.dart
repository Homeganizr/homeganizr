// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'path_place.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

PathPlace _$PathPlaceFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['id', 'name'],
    disallowNullValues: const ['id', 'name'],
  );
  return PathPlace(
    id: json['id'] as String,
    name: json['name'] as String,
    additionalProperties:
        PathPlace._extras(json, 'additionalProperties') == null
        ? const {}
        : PathPlace._readExtras(
            PathPlace._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$PathPlaceToJson(PathPlace instance) => <String, dynamic>{
  'id': instance.id,
  'name': instance.name,
};
