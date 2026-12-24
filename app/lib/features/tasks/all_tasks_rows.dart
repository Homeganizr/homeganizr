import 'dart:math' as math;

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/format/days.dart';
import '../../core/format/format.dart';
import '../../core/household/member_color.dart';
import '../../core/l10n/l10n.dart';
import '../../design/design.dart';
import '../../shell/shell.dart';
import 'schedule_words.dart';

/// The running tasks of All tasks, with the keys that sort them.
class RunningTasks extends ConsumerWidget {
  const RunningTasks(this.tasks, {super.key, required this.today, required this.sort});

  final List<RunningTask> tasks;

  /// The household's day.
  final String today;
  final Widget sort;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    final format = ref.watch(formatProvider);
    return _Section(
      id: 'running',
      title: texts.screensTasksRunning,
      head: Padding(
        padding: const EdgeInsets.only(bottom: ArcadeSpace.s4),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 20,
          runSpacing: 12,
          children: [
            Heading(texts.screensTasksRunning, look: HeadingLook.h2, tint: Tint.cyan, id: 'running'),
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [
                ExcludeSemantics(child: SmallLabel(texts.screensTasksSortLabel)),
                Flexible(child: IntrinsicWidth(child: sort)),
              ],
            ),
          ],
        ),
      ),
      columns: true,
      rows: [
        for (final task in tasks)
          _Row(
            key: ValueKey(task.id),
            id: task.id,
            title: task.title,
            schedule: _schedule(task.schedule, texts, format),
            next: _next(task, texts, format),
            time: switch (task.timeOfDay) {
              final time? => TimePlate(
                format.time(time.value),
                semanticLabel: '${texts.timeAt} ${format.time(time.value)}',
              ),
              null => null,
            },
            assignee: task.assignee,
            place: task.place,
          ),
      ],
    );
  }

  /// When it is next, and whether it is on Now already. Never since when.
  (String, bool)? _next(RunningTask task, AppLocalizations texts, Format format) {
    final date = task.nextDate;
    return switch (task.next) {
      TaskNext.nextToday => (texts.screensTasksNextToday, true),
      TaskNext.nextOnListNow => (texts.screensTasksNextListNow, true),
      TaskNext.nextDate when date == addDays(today, 1) => (texts.screensTasksNextTomorrow, false),
      TaskNext.nextDate when date != null => (format.shortDay(date, today: today), false),
      TaskNext.nextDeadline when date != null => (
        texts.screensTasksNextBy(date: format.shortDay(date, today: today)),
        false,
      ),
      TaskNextKnown() => (texts.screensTasksNextAnyTime, false),
      // A word of a newer server.
      TaskNextUnknown() => null,
    };
  }
}

/// The paused tasks of All tasks.
class PausedTasks extends ConsumerWidget {
  const PausedTasks(this.tasks, {super.key});

  final List<PausedTask> tasks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    final format = ref.watch(formatProvider);
    return _Section(
      id: 'paused',
      title: texts.screensTasksPaused,
      head: Padding(
        padding: const EdgeInsets.only(bottom: ArcadeSpace.s1),
        child: SectionHeader(texts.screensTasksPaused, id: 'paused', note: texts.screensTasksPausedNote),
      ),
      rows: [
        for (final task in tasks)
          _Row(
            key: ValueKey(task.id),
            id: task.id,
            title: task.title,
            schedule: _schedule(task.schedule, texts, format),
            paused: true,
            assignee: task.assignee,
            place: task.place,
          ),
      ],
    );
  }
}

String? _schedule(TaskSchedule schedule, AppLocalizations texts, Format format) => switch (schedule) {
  final AfterCompletionSchedule schedule => ScheduleWords(texts, format).afterCompletion(schedule),
  final CalendarSchedule schedule => ScheduleWords(texts, format).calendar(schedule),
  OneOffSchedule(when2: OneOffByDeadline()) => texts.screensUpcomingMetaDeadline,
  OneOffSchedule() => texts.screensUpcomingMetaOneOff,
  _ => null,
};

/// Cards on the phone, a table on the computer.
class _Section extends StatelessWidget {
  const _Section({required this.id, required this.title, required this.head, required this.rows, this.columns = false});

  final String id;
  final String title;
  final Widget head;

  /// The names of the columns stand above the rows of the table.
  final bool columns;
  final List<_Row> rows;

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final colors = context.colors;
    final line = BorderSide(color: colors.borderLine, width: 2);
    final Widget list;
    if (context.isComputer) {
      list = Face(
        look: FaceLook(face: colors.surfaceCard, edge: colors.borderLine, radius: ArcadeRadius.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (columns)
              // Each cell says itself what it is.
              ExcludeSemantics(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
                  decoration: BoxDecoration(border: Border(bottom: line)),
                  child: _Columns(
                    title: SmallLabel(texts.screensTasksColTask),
                    schedule: SmallLabel(texts.screensTasksColSchedule),
                    next: SmallLabel(texts.screensTasksColNext),
                    chips: SmallLabel(texts.screensTasksColWho),
                  ),
                ),
              ),
            RowList(
              gap: 0,
              children: [
                for (final (index, row) in rows.indexed)
                  DecoratedBox(
                    key: row.key,
                    decoration: BoxDecoration(border: index == 0 ? null : Border(top: line)),
                    child: Padding(padding: EdgeInsets.fromLTRB(18, index == 0 ? 14 : 16, 18, 14), child: row),
                  ),
              ],
            ),
          ],
        ),
      );
    } else {
      list = RowList(children: rows);
    }
    return Semantics(
      container: true,
      explicitChildNodes: true,
      identifier: 'section.$id',
      role: SemanticsRole.region,
      label: title,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [head, list]),
    );
  }
}

/// The columns of the table: the head and the rows have the same.
class _Columns extends StatelessWidget {
  const _Columns({required this.title, this.schedule, this.next, this.chips, this.edit});

  final Widget title;
  final Widget? schedule;
  final Widget? next;
  final Widget? chips;
  final Widget? edit;

  @override
  Widget build(BuildContext context) {
    const nothing = SizedBox.shrink();
    // The key as wide as its word in this language, with its padding, its edge and its slab.
    final word = naturalWidth(context, context.l10n.screensTasksEdit, context.type.display(12, spacing: 0.03));
    return Row(
      spacing: 20,
      children: [
        Expanded(flex: 125, child: title),
        Expanded(flex: 150, child: schedule ?? nothing),
        SizedBox(width: 150, child: next),
        Expanded(flex: 110, child: chips ?? nothing),
        SizedBox(
          width: math.max(84, word + 30),
          child: Align(alignment: Alignment.centerRight, heightFactor: 1, child: edit),
        ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.id,
    required this.title,
    required this.schedule,
    this.next,
    this.time,
    this.paused = false,
    this.assignee,
    this.place,
  });

  final String id;
  final String title;

  /// Null: a kind of schedule that this build does not know.
  final String? schedule;

  /// The words, and whether they are lit.
  final (String, bool)? next;
  final TimePlate? time;
  final bool paused;
  final HouseholdMember? assignee;
  final TaskPlace? place;

  String get _address => '/tasks/$id';

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final colors = context.colors;
    final type = context.type;
    final computer = context.isComputer;

    final schedule = switch (this.schedule) {
      final words? => ArcadeText(words, style: type.small),
      null => null,
    };
    final next = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 6,
      children: [
        if (!computer)
          ConstrainedBox(constraints: const BoxConstraints(minWidth: 40), child: SmallLabel(texts.screensTasksColNext)),
        if (paused) Tag(texts.screensTasksPausedTag, tint: TagTint.accent),
        if (this.next case (final words, final lit)?)
          ArcadeText(
            words,
            // On the computer the head of the column says it, and a screen reader does not get that head.
            semanticsLabel: computer ? '${texts.screensTasksColNext}: $words' : null,
            style: type.bodyStrong.copyWith(color: lit ? colors.stateLit : null),
          ),
        ?time,
      ],
    );
    final chips = [
      if (assignee case final member?) ArcadeChip.person(member.name, color: member.colour.mark),
      if (place case final place?) ArcadeChip.place(place.name),
    ];
    final edit = Padding(
      padding: const EdgeInsets.only(right: ArcadeDepth.sm, bottom: ArcadeDepth.sm),
      child: ArcadeButton.link(
        id: 'edit.$id',
        label: texts.screensTasksEdit,
        semanticLabel: texts.screensTasksEditName(title: title),
        url: _address,
        variant: ButtonVariant.secondary,
        size: ButtonSize.sm,
        onPressed: () => openEditor(context, _address),
      ),
    );
    final chipRow = chips.isEmpty ? null : Wrap(spacing: 6, runSpacing: 6, children: chips);

    return Semantics(
      container: true,
      explicitChildNodes: true,
      identifier: 'row.$id',
      child: computer
          ? _Columns(
              title: Align(alignment: Alignment.centerLeft, heightFactor: 1, child: _title(context)),
              schedule: schedule,
              next: next,
              chips: chipRow,
              edit: edit,
            )
          : Face(
              look: FaceLook(
                face: paused ? colors.none : colors.surfaceCard,
                edge: colors.borderLine,
                dashed: paused,
                radius: ArcadeRadius.md,
              ),
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 12,
                    children: [
                      Expanded(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 36),
                          child: Align(alignment: Alignment.centerLeft, heightFactor: 1, child: _title(context)),
                        ),
                      ),
                      edit,
                    ],
                  ),
                  const SizedBox(height: 4),
                  ?schedule,
                  Padding(padding: const EdgeInsets.only(top: 10), child: next),
                  if (chipRow != null) Padding(padding: const EdgeInsets.only(top: 12), child: chipRow),
                ],
              ),
            ),
    );
  }

  Widget _title(BuildContext context) {
    final colors = context.colors;
    return Pressable(
      onPressed: () => openEditor(context, _address),
      keys: PressKeys.link,
      selectable: true,
      semantics: (onTap) => SemanticsProperties(
        identifier: 'link.task.$id',
        label: title,
        link: true,
        linkUrl: Uri.parse(_address),
        onTap: onTap,
      ),
      builder: (context, state) => LinkRing(
        focused: state.focused,
        child: ArcadeText(
          title,
          style: context.type.taskTitle.copyWith(color: paused ? colors.textDim : null),
          rule: state.hovered ? TextRule(colors.stateLit, fromBaseline: 4 / 17) : null,
        ),
      ),
    );
  }
}
