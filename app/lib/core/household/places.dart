import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../api/gen/homeganizr_api.dart';
import '../query/query.dart';
import 'place_tree.dart';

export 'place_tree.dart';

part 'places.g.dart';

/// The places of the household as a tree. Read only: the Things screens add the writes.
@Riverpod(keepAlive: true)
class HouseholdPlaces extends _$HouseholdPlaces with Query<PlaceTree> {
  @override
  Answer<PlaceTree> build() => query(rereadOn: {LiveEvent.places}, staleAfter: const Duration(minutes: 1));

  @override
  Future<PlaceTree> read(HomeganizrApi api, CancelToken cancel) async =>
      PlaceTree((await api.places.listPlaces(cancelToken: cancel)).value);
}
