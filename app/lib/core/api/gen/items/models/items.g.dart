// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'items.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Items _$ItemsFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['items'],
    disallowNullValues: const ['items', 'next_cursor'],
  );
  return Items(
    items: (json['items'] as List<dynamic>)
        .map((e) => ItemRow.fromJson(e as Map<String, dynamic>))
        .toList(),
    nextCursor: json['next_cursor'] as String?,
    additionalProperties: Items._extras(json, 'additionalProperties') == null
        ? const {}
        : Items._readExtras(Items._extras(json, 'additionalProperties')),
  );
}

Map<String, dynamic> _$ItemsToJson(Items instance) => <String, dynamic>{
  'items': instance.items.map((e) => e.toJson()).toList(),
  'next_cursor': ?instance.nextCursor,
};
