import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/household/today.dart';
import '../../core/l10n/l10n.dart';
import '../../core/query/changes.dart';
import '../../design/design.dart';
import '../../shell/shell.dart';
import 'task_lists_query.dart';
import 'thing_tasks.dart';

/// The tasks at a place, on its page: the running ones in the order of All tasks, then the paused ones. A task at a place
/// inside this one is on the page of that place.
class PlaceTasks extends ConsumerWidget {
  const PlaceTasks(this.placeId, {super.key});

  final String placeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    final answer = ref.watch(taskListsProvider).withChanges(ref.watch(taskListChangesProvider));
    final lists = answer.data;
    bool isHere(List<TaskPlace> places) => places.any((place) => place.id == placeId);
    return PageSection(
      id: 'place.tasks',
      label: texts.placesTasksTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: ArcadeSpace.s6),
          SectionHeader(texts.placesTasksTitle, id: 'place.tasks'),
          if (lists == null)
            NotRead(
              id: 'place.tasks',
              answer: answer,
              loading: texts.screensTasksLoading,
              failed: texts.screensTasksLoadFailed,
              tryAgain: ref.read(taskListsProvider.notifier).tryAgain,
            )
          else
            ThingTasks(
              none: texts.placesTasksNone,
              today: ref.watch(householdDayProvider) ?? lists.today,
              tasks: [
                for (final task in lists.running)
                  if (isHere(task.places))
                    ItemTask(id: task.id, title: task.title, paused: false, next: task.next, nextDate: task.nextDate),
                for (final task in lists.paused)
                  if (isHere(task.places)) ItemTask(id: task.id, title: task.title, paused: true),
              ],
            ),
        ],
      ),
    );
  }
}
