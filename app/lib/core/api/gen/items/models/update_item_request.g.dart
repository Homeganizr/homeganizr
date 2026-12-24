// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'update_item_request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

UpdateItemRequest _$UpdateItemRequestFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    allowedKeys: const [
      'name',
      'notes',
      'quantity',
      'minimum',
      'expires_on',
      'no_quantity',
      'no_minimum',
      'no_expiry',
    ],
    disallowNullValues: const [
      'quantity',
      'minimum',
      'expires_on',
      'no_quantity',
      'no_minimum',
      'no_expiry',
    ],
  );
  return UpdateItemRequest(
    name: !json.containsKey('name')
        ? null
        : UpdateItemRequest._read_name(json['name']),
    notes: !json.containsKey('notes')
        ? null
        : UpdateItemRequest._read_notes(json['notes']),
    quantity: UpdateItemRequest._read_quantity(json['quantity']),
    minimum: UpdateItemRequest._read_minimum(json['minimum']),
    expiresOn: json['expires_on'] as String?,
    noQuantity: json['no_quantity'] as bool?,
    noMinimum: json['no_minimum'] as bool?,
    noExpiry: json['no_expiry'] as bool?,
  );
}

Map<String, dynamic> _$UpdateItemRequestToJson(UpdateItemRequest instance) =>
    <String, dynamic>{
      if (instance.name case final $value?)
        'name': UpdateItemRequest._write_name($value),
      if (instance.notes case final $value?)
        'notes': UpdateItemRequest._write_notes($value),
      'quantity': ?UpdateItemRequest._write_quantity(instance.quantity),
      'minimum': ?UpdateItemRequest._write_minimum(instance.minimum),
      'expires_on': ?instance.expiresOn,
      'no_quantity': ?instance.noQuantity,
      'no_minimum': ?instance.noMinimum,
      'no_expiry': ?instance.noExpiry,
    };
