import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/query/query.dart';
import '../items/items_queries.dart';

part 'search_query.g.dart';

/// The longest search that the server takes.
const searchLimit = 120;

/// What the household has by the name [q], the closest first. Each search is an entry of its own, so a late answer to an
/// older search never takes the place of a newer one.
@riverpod
class FoundThings extends _$FoundThings with Query<SearchResults> {
  @override
  Answer<SearchResults> build(String q) => query(rereadOn: itemEvents, staleAfter: const Duration(seconds: 30));

  @override
  Future<SearchResults> read(HomeganizrApi api, CancelToken cancel) =>
      api.items.searchThings(q: q, cancelToken: cancel);
}
