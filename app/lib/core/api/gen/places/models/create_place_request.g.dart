// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'create_place_request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

CreatePlaceRequest _$CreatePlaceRequestFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    allowedKeys: const ['parent_id', 'name'],
    requiredKeys: const ['parent_id', 'name'],
    disallowNullValues: const ['parent_id'],
  );
  return CreatePlaceRequest(
    parentId: json['parent_id'] as String,
    name: CreatePlaceRequest._read_name(json['name']),
  );
}

Map<String, dynamic> _$CreatePlaceRequestToJson(CreatePlaceRequest instance) =>
    <String, dynamic>{
      'parent_id': instance.parentId,
      'name': CreatePlaceRequest._write_name(instance.name),
    };
