// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'search_results.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SearchResults _$SearchResultsFromJson(Map<String, dynamic> json) {
  $checkKeys(
    json,
    requiredKeys: const ['results', 'more'],
    disallowNullValues: const ['results', 'more'],
  );
  return SearchResults(
    results: (json['results'] as List<dynamic>)
        .map((e) => SearchResult.fromJson(e as Map<String, dynamic>))
        .toList(),
    more: json['more'] as bool,
    additionalProperties:
        SearchResults._extras(json, 'additionalProperties') == null
        ? const {}
        : SearchResults._readExtras(
            SearchResults._extras(json, 'additionalProperties'),
          ),
  );
}

Map<String, dynamic> _$SearchResultsToJson(SearchResults instance) =>
    <String, dynamic>{
      'results': instance.results.map((e) => e.toJson()).toList(),
      'more': instance.more,
    };
