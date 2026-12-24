import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/query/query.dart';

part 'invites_query.g.dart';

/// The invites that wait for an answer. Only the household's owner may ask for them: watch this for the owner only,
/// because to watch it is to ask.
@riverpod
class WaitingInvites extends _$WaitingInvites with Query<List<Invite>> {
  @override
  Answer<List<Invite>> build() => query(rereadOn: {LiveEvent.invites}, staleAfter: const Duration(minutes: 1));

  @override
  Future<List<Invite>> read(HomeganizrApi api, CancelToken cancel) async =>
      (await api.members.listInvites(cancelToken: cancel)).value;
}
