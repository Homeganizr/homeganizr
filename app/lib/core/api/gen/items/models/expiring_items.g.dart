// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'expiring_items.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ExpiringItems _$ExpiringItemsFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['today', 'items', 'more'],
    disallowNullValues: const ['today', 'items', 'more'],
  );
  return ExpiringItems(
    today: json['today'] as String,
    items: (json['items'] as List<dynamic>)
        .map((e) => LocatedItem.fromJson(e as Map<String, dynamic>))
        .toList(),
    more: json['more'] as bool,
    additionalProperties:
        ExpiringItems._extras(json, 'additionalProperties') == null
        ? const {}
        : ExpiringItems._readExtras(
            ExpiringItems._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$ExpiringItemsToJson(ExpiringItems instance) =>
    <String, dynamic>{
      'today': instance.today,
      'items': instance.items.map((e) => e.toJson()).toList(),
      'more': instance.more,
    };
