// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'place.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Place _$PlaceFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['id', 'name'],
    disallowNullValues: const ['id', 'parent_id', 'name', 'picture'],
  );
  return Place(
    id: json['id'] as String,
    parentId: json['parent_id'] as String?,
    name: json['name'] as String,
    picture: json['picture'] == null
        ? null
        : Picture.fromJson(json['picture'] as Map<String, dynamic>),
    additionalProperties: Place._extras(json, 'additionalProperties') == null
        ? const {}
        : Place._readExtras(Place._extras(json, 'additionalProperties')),
  );
}

Map<String, dynamic> _$PlaceToJson(Place instance) => <String, dynamic>{
  'id': instance.id,
  'parent_id': ?instance.parentId,
  'name': instance.name,
  'picture': ?instance.picture?.toJson(),
};
