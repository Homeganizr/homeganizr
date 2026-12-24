// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'low_items.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

LowItems _$LowItemsFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['items', 'more'],
    disallowNullValues: const ['items', 'more'],
  );
  return LowItems(
    items: (json['items'] as List<dynamic>)
        .map((e) => LocatedItem.fromJson(e as Map<String, dynamic>))
        .toList(),
    more: json['more'] as bool,
    additionalProperties: LowItems._extras(json, 'additionalProperties') == null
        ? const {}
        : LowItems._readExtras(LowItems._extras(json, 'additionalProperties')),
  );
}

Map<String, dynamic> _$LowItemsToJson(LowItems instance) => <String, dynamic>{
  'items': instance.items.map((e) => e.toJson()).toList(),
  'more': instance.more,
};
