import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/query/query.dart';

part 'upcoming_query.g.dart';

/// What is planned for the next five weeks. The answer goes when the screen closes, so that a list from before what
/// this window did meanwhile never shows again. It gives no `dayOf`: Upcoming does not turn over at midnight while it is
/// in front, and is read again when the window comes back to the front.
@riverpod
class UpcomingTasks extends _$UpcomingTasks with Query<Upcoming> {
  @override
  Answer<Upcoming> build() =>
      query(rereadOn: {LiveEvent.tasks, LiveEvent.places, LiveEvent.members, LiveEvent.household});

  @override
  Future<Upcoming> read(HomeganizrApi api, CancelToken cancel) => api.now.getUpcoming(cancelToken: cancel);
}
