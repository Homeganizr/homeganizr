// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'move_item_request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

MoveItemRequest _$MoveItemRequestFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    allowedKeys: const ['place_id'],
    requiredKeys: const ['place_id'],
    disallowNullValues: const ['place_id'],
  );
  return MoveItemRequest(placeId: json['place_id'] as String);
}

Map<String, dynamic> _$MoveItemRequestToJson(MoveItemRequest instance) =>
    <String, dynamic>{'place_id': instance.placeId};
