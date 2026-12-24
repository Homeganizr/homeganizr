// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'picture.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Picture _$PictureFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['id', 'width', 'height'],
    disallowNullValues: const ['id', 'width', 'height'],
  );
  return Picture(
    id: json['id'] as String,
    width: Picture._read_width(json['width']),
    height: Picture._read_height(json['height']),
    additionalProperties: Picture._extras(json, 'additionalProperties') == null
        ? const {}
        : Picture._readExtras(Picture._extras(json, 'additionalProperties')),
  );
}

Map<String, dynamic> _$PictureToJson(Picture instance) => <String, dynamic>{
  'id': instance.id,
  'width': ?Picture._write_width(instance.width),
  'height': ?Picture._write_height(instance.height),
};
