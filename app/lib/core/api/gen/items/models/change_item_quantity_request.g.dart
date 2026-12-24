// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'change_item_quantity_request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ChangeItemQuantityRequest _$ChangeItemQuantityRequestFromJson(
  Map<String, dynamic> json,
) {
  $checkKeys(
    json,
    allowedKeys: const ['delta'],
    requiredKeys: const ['delta'],
    disallowNullValues: const ['delta'],
  );
  return ChangeItemQuantityRequest(
    delta: ChangeItemQuantityRequest._read_delta(json['delta']),
  );
}

Map<String, dynamic> _$ChangeItemQuantityRequestToJson(
  ChangeItemQuantityRequest instance,
) => <String, dynamic>{
  'delta': ?ChangeItemQuantityRequest._write_delta(instance.delta),
};
