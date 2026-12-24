import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/query/query.dart';

part 'now_query.g.dart';

/// What is on Now: the server's three lists, in the server's order. The last answer is kept while the member is on
/// another screen, so that coming back shows it at once and reads again behind it.
@Riverpod(keepAlive: true)
class NowTasks extends _$NowTasks with Query<Now> {
  @override
  Answer<Now> build() => query(
    rereadOn: {LiveEvent.tasks, LiveEvent.places, LiveEvent.members, LiveEvent.household},
    dayOf: (now) => now.today,
  );

  @override
  Future<Now> read(HomeganizrApi api, CancelToken cancel) => api.now.getNow(cancelToken: cancel);
}
