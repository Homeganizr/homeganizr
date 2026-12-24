import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../design/design.dart';
import 'sheet_basics.dart';
import 'sheet_parts.dart';

const _narrow = BoxConstraints(maxWidth: 560);

/// The rows, the banners, the menu and the dialog: the rest of the React app's sheet.
List<Spec> rowSpecs(BuildContext context) => [
  Spec(
    id: 'task',
    title: 'Task row',
    note:
        'Same row whether the task is for today or still open from an earlier day: the date is stated in plain text and '
        'nothing changes colour. Specimen text only; no task data.',
    children: [
      Specimen(
        onPage: true,
        child: _Tasks([
          _task(
            'curb',
            'Bulk trash to the curb',
            'First Wednesday, every 3 months',
            chips: const [ArcadeChip.person('Julien'), ArcadeChip.place('Garage')],
          ),
          _task('gutters', 'Clean gutters', 'Since Sun 29 Nov · one-off', chips: const [ArcadeChip.place('Garden')]),
          _task('smoke', 'Test smoke detectors', 'The 2nd, every 6 months · nobody, no room'),
          _task(
            'fridge',
            'Wipe the fridge shelves',
            'Done',
            status: TaskCardStatus.done,
            chips: const [ArcadeChip.place('Kitchen')],
          ),
        ]),
      ),
    ],
  ),
  Spec(
    id: 'undo',
    title: 'Undo window',
    note:
        'Completing or discarding never asks first. The row stays where it is for 6 seconds with an Undo key, a thin '
        'bar drains along its bottom edge, then the row folds away. Discarded rows go dashed and quiet. With reduced '
        'motion the bar is not shown.',
    children: [
      Specimen(
        onPage: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Tasks([
              _task(
                'plant',
                'Water the fiddle-leaf',
                'Done by Julien just now',
                status: TaskCardStatus.donePending,
                chips: const [ArcadeChip.person('Sam', color: MemberColor.yellow)],
                undo: undoRow('plant', 'Done', frozenAt: 0.6),
              ),
              _task(
                'gutters-undo',
                'Clean gutters',
                'Since Sun 29 Nov · one-off',
                status: TaskCardStatus.discardedPending,
                chips: const [ArcadeChip.place('Garden')],
                undo: undoRow('gutters', 'Discarded', frozenAt: 0.35),
              ),
            ]),
            const Padding(
              padding: EdgeInsets.only(top: ArcadeSpace.s5, bottom: ArcadeSpace.s3),
              child: SmallLabel('Above: done, pending · discarded, pending'),
            ),
          ],
        ),
      ),
    ],
  ),
  Spec(
    id: 'newVersion',
    title: 'New version',
    note:
        'Shown at the top of the page when the server runs a newer release than the open window. It stays until the '
        'Refresh key is pressed, which reloads the page once. Nothing reloads by itself, so nothing being typed is '
        'lost.',
    children: [
      Specimen(
        onPage: true,
        child: Padding(
          padding: const EdgeInsets.only(bottom: ArcadeSpace.s4),
          child: NewVersionNote(text: 'A new version is ready.', refreshLabel: 'Refresh', onRefresh: () {}),
        ),
      ),
    ],
  ),
  Spec(
    id: 'empty',
    title: 'Empty state',
    note:
        'Neutral and warm. It says what is (not) there and, when a filter caused it, offers a way back. It never '
        'congratulates, counts or keeps score.',
    children: [
      SampleGrid(
        columns: context.isWide ? 2 : 1,
        gap: 14,
        stretch: context.isWide,
        children: [
          const EmptyState(
            'Nothing planned for today',
            icon: ArcadeIcons.house,
            text: 'The house can look after itself for a bit.',
          ),
          EmptyState(
            'No tasks match',
            icon: ArcadeIcons.tasks,
            text: 'Try another word, or clear the filters to see every task.',
            action: ArcadeButton(id: 'show-all', label: 'Show every task', size: ButtonSize.sm, onPressed: () {}),
          ),
        ],
      ),
    ],
  ),
  const Spec(
    id: 'section',
    title: 'Section header',
    note: 'A cyan heading over a rule, with a small pixel note on the right.',
    children: [
      Specimen(
        onPage: true,
        maxWidth: 560,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeader('Today', note: 'Wednesday', level: 3),
            SectionHeader('Still open', note: 'From earlier days', level: 3),
          ],
        ),
      ),
    ],
  ),
  Spec(
    id: 'nav',
    title: 'Navigation',
    note:
        'On the phone the bottom bar holds Now, Upcoming, All tasks and the magenta Add key at the thumb end; House is '
        'a key in the top bar. On the computer all four stack in the left rail and Add task sits in each page header. '
        'The current screen is the key held down.',
    children: [
      Specimen(
        onPage: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 18,
          children: [
            _bar(context),
            Wrap(
              spacing: 14,
              runSpacing: 14,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const SmallLabel('Phone top bar:'),
                ArcadeButton(
                  id: 'house',
                  label: 'House',
                  icon: ArcadeIcons.house,
                  size: ButtonSize.sm,
                  onPressed: () {},
                ),
                ArcadeButton(
                  id: 'house-current',
                  label: 'House',
                  icon: ArcadeIcons.house,
                  size: ButtonSize.sm,
                  current: true,
                  onPressed: () {},
                ),
                const SmallLabel('Rest · current'),
              ],
            ),
          ],
        ),
      ),
    ],
  ),
  Spec(
    id: 'dialog',
    title: 'Dialog',
    note:
        'Floats on a magenta slab above a dimmed page. Kept for actions that cannot be undone. Focus moves in, Tab stays '
        'inside, Escape closes. The safe choice is the plain key; the copy states what happens and nothing else.',
    children: [
      Specimen(
        onPage: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(right: ArcadeDepth.lg),
              child: ExcludeFocus(
                child: ArcadeDialog(
                  id: 'sample',
                  barLabel: 'Delete task',
                  title: 'Delete this task?',
                  actions: [
                    ArcadeButton(id: 'sample.keep', label: 'Keep it', onPressed: _nothing),
                    ArcadeButton(
                      id: 'sample.delete',
                      label: 'Delete task',
                      variant: ButtonVariant.discard,
                      onPressed: _nothing,
                    ),
                  ],
                  children: [
                    DialogText(
                      ' leaves every list and nothing new turns up. This cannot be undone. If you only need a break '
                      'from it, pause it instead.',
                      strong: 'Bulk trash to the curb',
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 22),
            ArcadeButton(
              id: 'open-dialog',
              label: 'Open it for real',
              variant: ButtonVariant.secondary,
              onPressed: () => unawaited(
                showConfirmation(
                  context,
                  id: 'delete',
                  barLabel: 'Delete task',
                  title: 'Delete this task?',
                  text: 'This is a demonstration; nothing is deleted.',
                  keepLabel: 'Keep it',
                  confirmLabel: 'Delete task',
                  onConfirm: () => Future<void>.delayed(const Duration(seconds: 1)),
                  errorText: (_) => 'It could not be deleted. Try again.',
                ),
              ),
            ),
          ],
        ),
      ),
    ],
  ),
  scheduleSpec(context),
];

void _nothing() {}

class _Tasks extends StatelessWidget {
  const _Tasks(this.tasks);

  final List<Widget> tasks;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: ConstrainedBox(
      constraints: _narrow,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 10, children: tasks),
    ),
  );
}

TaskCard _task(
  String id,
  String title,
  String meta, {
  List<Widget> chips = const [],
  TaskCardStatus status = TaskCardStatus.open,
  UndoRow? undo,
}) => TaskCard(
  id: id,
  title: title,
  meta: meta,
  chips: chips,
  status: status,
  undo: undo,
  checkLabel: 'Done: $title',
  onOpen: _nothing,
  discardLabel: status == TaskCardStatus.open ? 'Discard' : null,
  discardSemanticLabel: 'Discard: $title',
  onDiscard: status == TaskCardStatus.open ? _nothing : null,
);

UndoRow undoRow(String id, String text, {double? frozenAt, String? next, VoidCallback onUndo = _nothing}) => UndoRow(
  id: id,
  text: text,
  leaves: 'Leaves the list in a few seconds',
  undoLabel: 'Undo',
  next: next,
  frozenAt: frozenAt,
  onUndo: onUndo,
);

/// The phone's bar, at any width.
Widget _bar(BuildContext context) {
  final wideLabel = context.isComputer ? context.type.pixel(11, height: 1.5, spacing: 0.02) : null;
  const keys = [
    ('now', ArcadeIcons.now, 'Now'),
    ('upcoming', ArcadeIcons.upcoming, 'Upcoming'),
    ('tasks', ArcadeIcons.tasks, 'All tasks'),
  ];
  return ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 420),
    child: Face(
      look: FaceLook(face: context.colors.surfaceCard, edge: context.colors.borderLine, radius: ArcadeRadius.md),
      padding: const EdgeInsets.fromLTRB(10, 10, 14, 14),
      child: Row(
        spacing: 8,
        children: [
          for (final (id, icon, label) in keys)
            Expanded(
              child: NavKey(
                id: id,
                icon: icon,
                label: label,
                url: '/$id',
                current: id == 'now',
                labelStyle: wideLabel,
                onPressed: _nothing,
              ),
            ),
          SizedBox(
            width: 76,
            child: NavKey(
              id: 'add',
              icon: ArcadeIcons.add,
              label: 'Add',
              url: '/tasks/new',
              add: true,
              labelStyle: wideLabel?.copyWith(fontWeight: FontWeight.w700),
              onPressed: _nothing,
            ),
          ),
        ],
      ),
    ),
  );
}
