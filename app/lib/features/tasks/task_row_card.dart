import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/format.dart';
import '../../core/household/member_color.dart';
import '../../core/l10n/l10n.dart';
import '../../design/design.dart';
import '../../shell/shell.dart';
import 'place_chips.dart';
import 'row_focus.dart';
import 'step_chip.dart';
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
    final said = note == null ? null : _RowNote(id: name, words: note.words(texts, format));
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
        ...placeChips(row.places),
        // Not in the undo time: what was left of a task that is done is nobody's concern.
        if (waiting == null) ...stepChip(texts, row.steps),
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

/// Why what was pressed on the row did not happen. It is brought into view when it comes: a row at the foot of the
/// window would get it behind the bar of a phone, or below the fold. At once, so there is no motion to reduce.
class _RowNote extends StatefulWidget {
  const _RowNote({required this.id, required this.words});

  final String id;
  final String words;

  @override
  State<_RowNote> createState() => _RowNoteState();
}

class _RowNoteState extends State<_RowNote> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? context.findRenderObject()?.showOnScreen() : null);
  }

  // No region: the window announces it. See `UndoWindow`.
  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    identifier: 'note.row.${widget.id}',
    child: Note(widget.words, look: NoteLook.field),
  );
}
