// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'item_detail.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ItemDetail _$ItemDetailFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['id', 'place_id', 'name', 'tasks', 'more_tasks'],
    disallowNullValues: const [
      'id',
      'place_id',
      'name',
      'notes',
      'quantity',
      'minimum',
      'expires_on',
      'picture',
      'tasks',
      'more_tasks',
    ],
  );
  return ItemDetail(
    id: json['id'] as String,
    placeId: json['place_id'] as String,
    name: json['name'] as String,
    notes: json['notes'] as String?,
    quantity: ItemDetail._read_quantity(json['quantity']),
    minimum: ItemDetail._read_minimum(json['minimum']),
    expiresOn: json['expires_on'] as String?,
    picture: json['picture'] == null
        ? null
        : Picture.fromJson(json['picture'] as Map<String, dynamic>),
    tasks: (json['tasks'] as List<dynamic>)
        .map((e) => ItemTask.fromJson(e as Map<String, dynamic>))
        .toList(),
    moreTasks: json['more_tasks'] as bool,
    additionalProperties:
        ItemDetail._extras(json, 'additionalProperties') == null
        ? const {}
        : ItemDetail._readExtras(
            ItemDetail._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$ItemDetailToJson(ItemDetail instance) =>
    <String, dynamic>{
      'id': instance.id,
      'place_id': instance.placeId,
      'name': instance.name,
      'notes': ?instance.notes,
      'quantity': ?ItemDetail._write_quantity(instance.quantity),
      'minimum': ?ItemDetail._write_minimum(instance.minimum),
      'expires_on': ?instance.expiresOn,
      'picture': ?instance.picture?.toJson(),
      'tasks': instance.tasks.map((e) => e.toJson()).toList(),
      'more_tasks': instance.moreTasks,
    };
