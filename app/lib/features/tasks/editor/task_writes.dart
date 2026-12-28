import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/live/live_event.dart';
import '../../../core/query/query_hub.dart';
import '../../../core/query/write.dart';
import '../now_query.dart';
import '../task_lists_query.dart';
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
    busyWords: true,
  );

  /// Pauses or resumes a task, whatever is typed in the form.
  Future<Outcome<SavedTask>> setPaused(String taskId, {required bool paused}) => write(
    _ref,
    (api) => paused ? api.tasks.pauseTask(taskId: taskId) : api.tasks.resumeTask(taskId: taskId),
    after: (saved) {
      final open = openTaskProvider(taskId);
      // Also over a read that started after the request: nobody knows which of the two the server handled first, and
      // the task is read again right after.
      // The getter that Riverpod names in its place does not exist yet.
      // ignore: deprecated_member_use
      if (saved != null && _ref.exists(open)) {
        if (_ref.read(open).data case final task?) {
          _ref.read(open.notifier).put(task.copyWith(paused: saved.paused), then: false);
        }
      }
      _changed();
    },
    busyWords: true,
  );

  /// Ticks a step for the open occurrence of its task, or takes the tick away. It shows at once, whatever is typed in the
  /// form.
  Future<Outcome<void>> tick(String occurrenceId, String stepId, {required bool ticked}) => write(
    _ref,
    (api) => api.tasks.setStepTicked(
      occurrenceId: occurrenceId,
      stepId: stepId,
      body: StepTick(ticked: ticked),
    ),
    after: (_) => _changed(),
    shown: [
      _ref.read(openTaskChangesProvider.notifier).lay(
        (occurrenceId, stepId),
        (task) => task.openOccurrenceId != occurrenceId
            ? task
            : task.copyWith(
                steps: [for (final step in task.steps) step.id == stepId ? step.copyWith(ticked: ticked) : step],
              ),
      ),
    ],
    busyWords: true,
  );

  /// The task leaves All tasks and Now at once. Upcoming keeps no answer to show it from.
  Future<Outcome<void>> delete(String taskId) => writeDelete(
    _ref,
    (api) => api.tasks.deleteTask(taskId: taskId),
    after: _changed,
    shown: [
      _ref
          .read(taskListChangesProvider.notifier)
          .lay(
            taskId,
            (lists) => lists.copyWith(
              running: lists.running.where((task) => task.id != taskId).toList(),
              paused: lists.paused.where((task) => task.id != taskId).toList(),
            ),
          ),
      _ref.read(nowChangesProvider.notifier).lay(taskId, (now) {
        List<NowEntry> others(List<NowEntry> entries) => entries.where((entry) => entry.taskId != taskId).toList();
        return now.copyWith(
          dueToday: others(now.dueToday),
          stillOpen: others(now.stillOpen),
          anyTime: others(now.anyTime),
        );
      }),
    ],
  );

  void _changed() => _ref.read(queryHubProvider).event(LiveEvent.tasks);
}

@Riverpod(keepAlive: true)
TaskWrites taskWrites(Ref ref) => TaskWrites(ref);
