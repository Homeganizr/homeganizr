import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/live/live_event.dart';
import '../../../core/query/query_hub.dart';
import '../../../core/query/write.dart';
import 'open_task_query.dart';

part 'task_writes.g.dart';

/// What the editor sends. A write of a task changes every list of tasks, so each one tells the queries what the live
/// message would tell them, without waiting for it.
class TaskWrites {
  TaskWrites(this._ref);

  final Ref _ref;

  /// A new task, or the changes of the task [taskId].
  Future<Outcome<SavedTask>> save(String? taskId, TaskInput input) => write(
    _ref,
    (api) => taskId == null ? api.tasks.createTask(body: input) : api.tasks.updateTask(taskId: taskId, body: input),
    after: (_) => _changed(),
  );

  /// Pauses or resumes a task, whatever is typed in the form.
  Future<Outcome<SavedTask>> setPaused(String taskId, {required bool paused}) {
    final open = openTaskProvider(taskId);
    final lastRead = _ref.read(queryHubProvider).lastRead;
    return write(
      _ref,
      (api) => paused ? api.tasks.pauseTask(taskId: taskId) : api.tasks.resumeTask(taskId: taskId),
      after: (saved) {
        // A read that started after this request can be newer than its answer: then the read stands.
        // The getter that Riverpod names in its place does not exist yet.
        // ignore: deprecated_member_use
        if (saved != null && _ref.exists(open)) {
          final shown = _ref.read(open);
          if (shown.data case final task? when shown.readNumber <= lastRead) {
            _ref.read(open.notifier).put(task.copyWith(paused: saved.paused), then: false);
          }
        }
        _changed();
      },
    );
  }

  Future<Outcome<void>> delete(String taskId) =>
      writeDelete(_ref, (api) => api.tasks.deleteTask(taskId: taskId), after: _changed);

  void _changed() => _ref.read(queryHubProvider).event(LiveEvent.tasks);
}

@Riverpod(keepAlive: true)
TaskWrites taskWrites(Ref ref) => TaskWrites(ref);
