import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/query/query.dart';

part 'upcoming_query.g.dart';

/// What is planned for the next five weeks. The answer goes when the member leaves the screen, so that an old copy never
/// shows on return.
@riverpod
class UpcomingTasks extends _$UpcomingTasks with Query<Upcoming> {
  @override
  Answer<Upcoming> build() =>
      query(rereadOn: {LiveEvent.tasks, LiveEvent.places, LiveEvent.members, LiveEvent.household});

  @override
  Future<Upcoming> read(HomeganizrApi api, CancelToken cancel) => api.now.getUpcoming(cancelToken: cancel);
}
