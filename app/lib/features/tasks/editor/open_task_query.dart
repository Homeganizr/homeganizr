import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/query/changes.dart';
import '../../../core/query/query.dart';
import '../../../core/session/session.dart';

part 'open_task_query.g.dart';

/// The task that is open in the editor. The form starts from the first answer. What later answers bring shows around the
/// form, and in every field that the member did not change.
@riverpod
class OpenTask extends _$OpenTask with Query<TaskDetail> {
  @override
  Answer<TaskDetail> build(String taskId) => query(rereadOn: {LiveEvent.tasks, LiveEvent.places, LiveEvent.items});

  @override
  Future<TaskDetail> read(HomeganizrApi api, CancelToken cancel) =>
      api.tasks.getTask(taskId: taskId, cancelToken: cancel);
}

/// What this window ticked in an [OpenTask] and no read has brought back yet.
@Riverpod(keepAlive: true)
class OpenTaskChanges extends _$OpenTaskChanges with Changes<TaskDetail> {
  @override
  List<LaidChange<TaskDetail>> build() {
    ref.watch(sessionNumberProvider);
    return const [];
  }
}
