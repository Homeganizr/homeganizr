// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'search_result.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SearchResult _$SearchResultFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['kind', 'id', 'name', 'path'],
    disallowNullValues: const ['kind', 'id', 'name', 'path', 'picture'],
  );
  return SearchResult(
    kind: SearchResult._read_kind(json['kind']),
    id: json['id'] as String,
    name: json['name'] as String,
    path: (json['path'] as List<dynamic>)
        .map((e) => PathPlace.fromJson(e as Map<String, dynamic>))
        .toList(),
    picture: json['picture'] == null
        ? null
        : Picture.fromJson(json['picture'] as Map<String, dynamic>),
    additionalProperties:
        SearchResult._extras(json, 'additionalProperties') == null
        ? const {}
        : SearchResult._readExtras(
            SearchResult._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$SearchResultToJson(SearchResult instance) =>
    <String, dynamic>{
      'kind': ?SearchResult._write_kind(instance.kind),
      'id': instance.id,
      'name': instance.name,
      'path': instance.path.map((e) => e.toJson()).toList(),
      'picture': ?instance.picture?.toJson(),
    };
