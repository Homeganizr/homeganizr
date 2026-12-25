import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/format.dart';
import '../../core/household/member_color.dart';
import '../../core/l10n/l10n.dart';
import '../../design/design.dart';
import '../../shell/shell.dart';
import 'row_focus.dart';
import 'task_actions.dart';
import 'task_row.dart';
import 'undo_window.dart';

/// One row of Now or of Upcoming, with its undo time. Without an occurrence it can only be read.
class TaskRowCard extends ConsumerWidget {
  const TaskRowCard(
    this.item, {
    super.key,
    required this.surface,
    required this.name,
    required this.group,
    required this.today,
    required this.checkLabel,
    required this.meta,
    required this.focus,
    this.compact = false,
  });

  final TaskItem item;
  final TaskSurface surface;

  /// Its name on the screen, as [focus] knows it. On Upcoming a task is on several dates.
  final String name;

  /// The section of Now, or the date of Upcoming.
  final String group;

  /// The household's day.
  final String today;
  final String checkLabel;

  /// The line under the title.
  final String? meta;
  final TaskRowFocus focus;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    final format = ref.watch(formatProvider);
    final TaskItem(:row, :waiting, :note, :gone) = item;
    final TaskRow(:title, :address, occurrenceId: id) = row;
    final busy = ref.watch(taskActionsProvider.select((asked) => asked.isBusy(id)));
    UndoWindow window() => ref.read(undoWindowProvider(surface).notifier);
    // No region: the window announces it. See `UndoWindow`.
    final said = note == null
        ? null
        : Semantics(
            container: true,
            identifier: 'note.row.$name',
            child: Note(note.words(texts, format), look: NoteLook.field),
          );
    if (gone) return said!;
    final card = TaskCard(
      id: name,
      compact: compact,
      title: title,
      checkLabel: checkLabel,
      plain: id == null,
      status: switch (waiting?.action) {
        TaskAction.complete => TaskCardStatus.donePending,
        TaskAction.discard => TaskCardStatus.discardedPending,
        null => TaskCardStatus.open,
      },
      // Back after Undo while its writes are on their way. In its undo time the row has its own guards.
      busy: waiting == null && busy,
      leaving: waiting?.leaving ?? false,
      onGone: id == null ? null : () => window().gone(id),
      // The check only completes. Undo takes that back.
      onCheckedChange: (checked) => checked ? window().done(row, group) : null,
      discardLabel: id == null ? null : texts.taskCardDiscard,
      discardSemanticLabel: id == null ? null : texts.taskCardDiscardLabel(title: title),
      onDiscard: id == null ? null : () => window().discard(row, group),
      undo: waiting == null || id == null
          ? null
          : UndoRow(
              id: name,
              text: waiting.action == TaskAction.complete ? texts.undoDone : texts.undoDiscarded,
              leaves: texts.undoLeaves,
              undoLabel: texts.undoUndo,
              semanticLabel: waiting.action == TaskAction.complete
                  ? texts.undoNameDone(title: title)
                  : texts.undoNameDiscarded(title: title),
              next: switch (waiting.next) {
                final next? => nextOneWords(texts, format, next.date, today: today),
                null => null,
              },
              focusNode: focus.of(name, RowPart.undo),
              onUndo: () => window().undo(id),
            ),
      checkFocusNode: focus.of(name, RowPart.check),
      titleFocusNode: focus.of(name, RowPart.title),
      discardFocusNode: focus.of(name, RowPart.discard),
      url: address,
      onOpen: () => openEditor(context, address),
      time: switch (row.timeOfDay) {
        final time? => TimePlate(format.time(time.value), semanticLabel: '${texts.timeAt} ${format.time(time.value)}'),
        null => null,
      },
      meta: meta,
      chips: [
        if (row.assignee case final member?) ArcadeChip.person(member.name, color: member.colour.mark),
        if (row.place case final place?) ArcadeChip.place(place.name),
      ],
    );
    // The column is there without a note too, so that the card stays the same widget when one comes.
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        card,
        if (said != null)
          Padding(
            padding: const EdgeInsets.only(top: ArcadeSpace.s2),
            child: said,
          ),
      ],
    );
  }
}
