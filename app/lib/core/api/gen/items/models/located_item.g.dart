// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'located_item.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

LocatedItem _$LocatedItemFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['id', 'place_id', 'name', 'path'],
    disallowNullValues: const [
      'id',
      'place_id',
      'name',
      'quantity',
      'minimum',
      'expires_on',
      'path',
      'picture',
    ],
  );
  return LocatedItem(
    id: json['id'] as String,
    placeId: json['place_id'] as String,
    name: json['name'] as String,
    quantity: LocatedItem._read_quantity(json['quantity']),
    minimum: LocatedItem._read_minimum(json['minimum']),
    expiresOn: json['expires_on'] as String?,
    path: (json['path'] as List<dynamic>)
        .map((e) => PathPlace.fromJson(e as Map<String, dynamic>))
        .toList(),
    picture: json['picture'] == null
        ? null
        : Picture.fromJson(json['picture'] as Map<String, dynamic>),
    additionalProperties:
        LocatedItem._extras(json, 'additionalProperties') == null
        ? const {}
        : LocatedItem._readExtras(
            LocatedItem._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$LocatedItemToJson(LocatedItem instance) =>
    <String, dynamic>{
      'id': instance.id,
      'place_id': instance.placeId,
      'name': instance.name,
      'quantity': ?LocatedItem._write_quantity(instance.quantity),
      'minimum': ?LocatedItem._write_minimum(instance.minimum),
      'expires_on': ?instance.expiresOn,
      'path': instance.path.map((e) => e.toJson()).toList(),
      'picture': ?instance.picture?.toJson(),
    };
