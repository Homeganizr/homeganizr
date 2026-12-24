// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'reorder_places_request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ReorderPlacesRequest _$ReorderPlacesRequestFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    allowedKeys: const ['place_ids'],
    requiredKeys: const ['place_ids'],
    disallowNullValues: const ['place_ids'],
  );
  return ReorderPlacesRequest(
    placeIds: (json['place_ids'] as List<dynamic>)
        .map((e) => e as String)
        .toList(),
  );
}

Map<String, dynamic> _$ReorderPlacesRequestToJson(
  ReorderPlacesRequest instance,
) => <String, dynamic>{'place_ids': instance.placeIds};
