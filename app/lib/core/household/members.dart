import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../api/gen/homeganizr_api.dart';
import '../query/query.dart';

part 'members.g.dart';

/// The members of the household, the oldest first. Read only: the House screen adds the writes.
@Riverpod(keepAlive: true)
class HouseholdMembers extends _$HouseholdMembers with Query<List<ListedMember>> {
  @override
  Answer<List<ListedMember>> build() => query(rereadOn: {LiveEvent.members}, staleAfter: const Duration(minutes: 1));

  @override
  Future<List<ListedMember>> read(HomeganizrApi api, CancelToken cancel) async =>
      (await api.members.listMembers(cancelToken: cancel)).value;
}
