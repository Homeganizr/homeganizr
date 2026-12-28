import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/query/write.dart';
import '../task_actions.dart';
import 'steps_field.dart';
import 'task_writes.dart';

/// The steps in the editor, and the ticks that go to the server at once.
class TaskSteps extends ConsumerStatefulWidget {
  const TaskSteps({super.key, required this.task});

  /// The task as it was last read. Null for a new one.
  final TaskDetail? task;

  @override
  ConsumerState<TaskSteps> createState() => _TaskStepsState();
}

class _TaskStepsState extends ConsumerState<TaskSteps> {
  String? _note;

  Future<void> _tick(String occurrenceId, String stepId, bool ticked) async {
    if (_note != null) setState(() => _note = null);
    final outcome = await ref.read(taskWritesProvider).tick(occurrenceId, stepId, ticked: ticked);
    if (!mounted) return;
    // Handled or changed elsewhere: the task that is read again says it.
    if (outcome is Refused<void> && !isHandledElsewhere(outcome)) {
      setState(() => _note = outcome.words ?? context.l10n.screensEditorStepsTickFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final task = widget.task;
    final occurrence = task?.openOccurrenceId;
    return StepsField(
      ticked: task == null || occurrence == null ? null : {for (final step in task.steps) step.id: step.ticked},
      onTick: (id, ticked) => _tick(occurrence!, id, ticked),
      tickNote: _note,
    );
  }
}
