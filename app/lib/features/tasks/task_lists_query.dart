import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/query/changes.dart';
import '../../core/query/query.dart';
import '../../core/session/session.dart';

part 'task_lists_query.g.dart';

/// Every task of the household: the running ones and the paused ones, each list in the server's order. The last answer
/// is kept, so that a return from the editor shows it at once.
@Riverpod(keepAlive: true)
class TaskLists extends _$TaskLists with Query<TaskList> {
  @override
  Answer<TaskList> build() => query(
    rereadOn: {LiveEvent.tasks, LiveEvent.places, LiveEvent.members, LiveEvent.household},
    dayOf: (lists) => lists.today,
  );

  @override
  Future<TaskList> read(HomeganizrApi api, CancelToken cancel) => api.tasks.listTasks(cancelToken: cancel);
}

/// What this window changed in [TaskLists] and no read has brought back yet: the deleted tasks.
@Riverpod(keepAlive: true)
class TaskListChanges extends _$TaskListChanges with Changes<TaskList> {
  @override
  List<LaidChange<TaskList>> build() {
    ref.watch(sessionNumberProvider);
    return const [];
  }
}
