// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'item.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Item _$ItemFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['id', 'place_id', 'name'],
    disallowNullValues: const [
      'id',
      'place_id',
      'name',
      'notes',
      'quantity',
      'minimum',
      'expires_on',
      'picture',
    ],
  );
  return Item(
    id: json['id'] as String,
    placeId: json['place_id'] as String,
    name: json['name'] as String,
    notes: json['notes'] as String?,
    quantity: Item._read_quantity(json['quantity']),
    minimum: Item._read_minimum(json['minimum']),
    expiresOn: json['expires_on'] as String?,
    picture: json['picture'] == null
        ? null
        : Picture.fromJson(json['picture'] as Map<String, dynamic>),
    additionalProperties: Item._extras(json, 'additionalProperties') == null
        ? const {}
        : Item._readExtras(Item._extras(json, 'additionalProperties')),
  );
}

Map<String, dynamic> _$ItemToJson(Item instance) => <String, dynamic>{
  'id': instance.id,
  'place_id': instance.placeId,
  'name': instance.name,
  'notes': ?instance.notes,
  'quantity': ?Item._write_quantity(instance.quantity),
  'minimum': ?Item._write_minimum(instance.minimum),
  'expires_on': ?instance.expiresOn,
  'picture': ?instance.picture?.toJson(),
};
