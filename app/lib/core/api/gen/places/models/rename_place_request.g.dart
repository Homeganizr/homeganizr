// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'rename_place_request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

RenamePlaceRequest _$RenamePlaceRequestFromJson(Map<String, dynamic> json) {
  $checkKeys(json, allowedKeys: const ['name'], requiredKeys: const ['name']);
  return RenamePlaceRequest(name: RenamePlaceRequest._read_name(json['name']));
}

Map<String, dynamic> _$RenamePlaceRequestToJson(RenamePlaceRequest instance) =>
    <String, dynamic>{'name': RenamePlaceRequest._write_name(instance.name)};
