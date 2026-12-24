// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'item_row.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ItemRow _$ItemRowFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['id', 'place_id', 'name'],
    disallowNullValues: const [
      'id',
      'place_id',
      'name',
      'quantity',
      'minimum',
      'expires_on',
      'picture',
    ],
  );
  return ItemRow(
    id: json['id'] as String,
    placeId: json['place_id'] as String,
    name: json['name'] as String,
    quantity: ItemRow._read_quantity(json['quantity']),
    minimum: ItemRow._read_minimum(json['minimum']),
    expiresOn: json['expires_on'] as String?,
    picture: json['picture'] == null
        ? null
        : Picture.fromJson(json['picture'] as Map<String, dynamic>),
    additionalProperties: ItemRow._extras(json, 'additionalProperties') == null
        ? const {}
        : ItemRow._readExtras(ItemRow._extras(json, 'additionalProperties')),
  );
}

Map<String, dynamic> _$ItemRowToJson(ItemRow instance) => <String, dynamic>{
  'id': instance.id,
  'place_id': instance.placeId,
  'name': instance.name,
  'quantity': ?ItemRow._write_quantity(instance.quantity),
  'minimum': ?ItemRow._write_minimum(instance.minimum),
  'expires_on': ?instance.expiresOn,
  'picture': ?instance.picture?.toJson(),
};
