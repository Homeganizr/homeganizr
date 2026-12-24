// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'move_place_request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

MovePlaceRequest _$MovePlaceRequestFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    allowedKeys: const ['parent_id'],
    requiredKeys: const ['parent_id'],
    disallowNullValues: const ['parent_id'],
  );
  return MovePlaceRequest(parentId: json['parent_id'] as String);
}

Map<String, dynamic> _$MovePlaceRequestToJson(MovePlaceRequest instance) =>
    <String, dynamic>{'parent_id': instance.parentId};
