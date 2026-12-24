import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/query/confirm_write.dart';
import '../../../core/query/write.dart';
import '../../../design/design.dart';
import 'editor_parts.dart';
import 'task_writes.dart';

/// "Pause or delete". Both act at once and are requests of their own: what is typed in the form is neither sent nor lost.
class LifePanel extends ConsumerStatefulWidget {
  const LifePanel({super.key, required this.task, required this.onDeleting, required this.onDeleted});

  /// As the server has it now, not as it is typed.
  final TaskDetail task;

  /// True when the delete is sent, false when it was refused. A live read can say that the task is gone before the
  /// delete is answered: the screen must wait for the answer.
  final ValueChanged<bool> onDeleting;
  final VoidCallback onDeleted;

  @override
  ConsumerState<LifePanel> createState() => _LifePanelState();
}

class _LifePanelState extends ConsumerState<LifePanel> {
  final _switching = OnceGuard();

  /// What the switch was set to, until the server has answered.
  bool? _wanted;
  String? _problem;

  @override
  void dispose() {
    _switching.dispose();
    super.dispose();
  }

  Future<void> _setPaused(bool paused) => _switching.run(() async {
    setState(() {
      _wanted = paused;
      _problem = null;
    });
    final outcome = await ref.read(taskWritesProvider).setPaused(widget.task.id, paused: paused);
    if (!mounted) return;
    setState(() {
      _wanted = null;
      if (outcome is Refused<SavedTask>) _problem = outcome.words ?? context.l10n.screensEditorNoteFailed;
    });
  });

  Future<void> _delete() async {
    final texts = context.l10n;
    final TaskDetail(:id, :title, :paused, :schedule) = widget.task;
    final onDeleting = widget.onDeleting;
    final deleted = await confirmWrite(
      context,
      id: 'delete',
      barLabel: texts.screensEditorDeleteBar,
      title: texts.screensEditorDeleteTitle,
      // The name stands first in every language, and `strong` shows it.
      strong: title,
      text: plainText(
        schedule is OneOffSchedule || paused
            ? texts.screensEditorDeleteTextOneOff(name: '')
            : texts.screensEditorDeleteText(name: ''),
      ),
      keepLabel: texts.screensEditorKeepKey,
      confirmLabel: texts.screensEditorDeleteConfirmKey,
      failedText: texts.screensEditorNoteFailed,
      send: () async {
        onDeleting(true);
        final outcome = await ref.read(taskWritesProvider).delete(id);
        if (outcome is! Done<void>) onDeleting(false);
        return outcome;
      },
    );
    if (deleted && mounted) widget.onDeleted();
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final task = widget.task;
    final small = context.type.small;
    final delete = FlexWrap(
      columnGap: 20,
      rowGap: 12,
      children: [
        FlexItem(basis: 220, grow: true, child: ArcadeText(texts.screensEditorDeleteHint, style: small)),
        Padding(
          padding: const EdgeInsets.only(right: ArcadeDepth.md, bottom: ArcadeDepth.md),
          child: ArcadeButton(
            id: 'delete',
            label: texts.screensEditorDeleteKey,
            variant: ButtonVariant.discard,
            onPressed: () => unawaited(_delete()),
          ),
        ),
      ],
    );
    if (task.schedule is OneOffSchedule) return delete;
    return FormStack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FlexWrap(
              columnGap: 20,
              rowGap: 12,
              children: [
                ListenableBuilder(
                  listenable: _switching,
                  builder: (context, _) => ArcadeToggle(
                    id: 'paused',
                    label: texts.screensEditorPausedSwitch,
                    value: _wanted ?? task.paused,
                    busy: _switching.busy,
                    onChanged: (paused) => unawaited(_setPaused(paused)),
                  ),
                ),
                FlexItem(basis: 220, grow: true, child: ArcadeText(texts.screensEditorPausedHint, style: small)),
              ],
            ),
            NoteRegion(
              id: 'paused',
              gap: 12,
              child: _problem == null ? null : Note(_problem!, look: NoteLook.field),
            ),
          ],
        ),
        Ruled(child: delete),
      ],
    );
  }
}
