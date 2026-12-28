import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/format/format.dart';
import '../../core/l10n/l10n.dart';
import '../../design/design.dart';
import '../../shell/shell.dart';
import 'next_words.dart';

/// The current tasks that name a thing, on the page of an item or of a place. Each opens its editor, which comes back to
/// that page.
class ThingTasks extends ConsumerWidget {
  const ThingTasks({super.key, required this.tasks, this.more = false, required this.none, required this.today});

  final List<ItemTask> tasks;

  /// The server has more than it gave.
  final bool more;

  /// What is said when there is no task.
  final String none;

  /// The household's day.
  final String today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    final format = ref.watch(formatProvider);
    if (tasks.isEmpty) return ArcadeText(none, style: context.type.bodyDim);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RowList(
          children: [
            for (final task in tasks)
              ArcadeRow(
                key: ValueKey(task.id),
                id: 'task.${task.id}',
                name: task.title,
                url: '/tasks/${task.id}',
                onOpen: () => openEditor(context, '/tasks/${task.id}'),
                tags: [if (task.paused) Tag(texts.screensTasksPausedTag, tint: TagTint.accent)],
                lines: [?_next(task, texts, format)],
              ),
          ],
        ),
        if (more)
          Padding(
            padding: const EdgeInsets.only(top: ArcadeSpace.s3),
            child: Note(texts.itemTasksMore, look: NoteLook.field),
          ),
      ],
    );
  }

  String? _next(ItemTask task, AppLocalizations texts, Format format) {
    final date = task.nextDate;
    // The day has turned and the tasks are being read again. A passed date is never said.
    if (task.paused || (date != null && date.compareTo(today) < 0)) return null;
    return nextWords(task.next, date, today: today, texts: texts, format: format)?.$1;
  }
}
