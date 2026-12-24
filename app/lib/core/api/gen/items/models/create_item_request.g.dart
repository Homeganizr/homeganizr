// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'create_item_request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

CreateItemRequest _$CreateItemRequestFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    allowedKeys: const [
      'place_id',
      'name',
      'notes',
      'quantity',
      'minimum',
      'expires_on',
    ],
    requiredKeys: const ['place_id', 'name'],
    disallowNullValues: const ['place_id', 'quantity', 'minimum', 'expires_on'],
  );
  return CreateItemRequest(
    placeId: json['place_id'] as String,
    name: CreateItemRequest._read_name(json['name']),
    notes: !json.containsKey('notes')
        ? null
        : CreateItemRequest._read_notes(json['notes']),
    quantity: CreateItemRequest._read_quantity(json['quantity']),
    minimum: CreateItemRequest._read_minimum(json['minimum']),
    expiresOn: json['expires_on'] as String?,
  );
}

Map<String, dynamic> _$CreateItemRequestToJson(CreateItemRequest instance) =>
    <String, dynamic>{
      'place_id': instance.placeId,
      'name': CreateItemRequest._write_name(instance.name),
      if (instance.notes case final $value?)
        'notes': CreateItemRequest._write_notes($value),
      'quantity': ?CreateItemRequest._write_quantity(instance.quantity),
      'minimum': ?CreateItemRequest._write_minimum(instance.minimum),
      'expires_on': ?instance.expiresOn,
    };
