import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/query/query.dart';

part 'household_creation.g.dart';

/// Whether anybody may start a household on this server. Public.
@riverpod
class HouseholdCreationState extends _$HouseholdCreationState with Query<HouseholdCreation> {
  @override
  Answer<HouseholdCreation> build() => query(needsSession: false);

  @override
  Future<HouseholdCreation> read(HomeganizrApi api, CancelToken cancel) =>
      api.session.getHouseholdCreation(cancelToken: cancel);
}
