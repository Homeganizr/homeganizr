import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/format/format.dart';
import '../../core/household/member_color.dart';
import '../../core/l10n/l10n.dart';
import '../../core/l10n/language.dart';
import '../../core/query/query.dart';
import '../../design/design.dart';
import '../../shell/shell.dart';
import 'now_query.dart';
import 'row_focus.dart';
import 'schedule_words.dart';
import 'task_actions.dart';
import 'task_filters.dart';
import 'task_row.dart';
import 'undo_window.dart';

final _window = undoWindowProvider(TaskSurface.now);

/// Now: what the household has to do, in the server's three lists and the server's order. A row can be done or
/// discarded. It then stays in its place for the undo time.
class NowScreen extends ConsumerStatefulWidget {
  const NowScreen({super.key});

  @override
  ConsumerState<NowScreen> createState() => _NowScreenState();
}

class _NowScreenState extends ConsumerState<NowScreen> {
  late final _focus = RowFocus(toPageHeading: () => ScreenHeading.focusOn(context));

  @override
  void initState() {
    super.initState();
    // The editor saved a task that first shows here on a later day. The screen says so until the next action.
    final date = takeSavedFor(context);
    if (date == null) return;
    // No provider may change while the widgets are being built.
    scheduleMicrotask(() {
      if (mounted) ref.read(_window.notifier).tell(SavedForLater(date));
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final answer = ref.watch(nowTasksProvider);
    final window = ref.watch(_window);
    ref.listen(_window.select((window) => window.said), (_, said) {
      if (said != null) announce(context, said.words);
    });
    final format = ref.watch(formatProvider);
    final lists = ref.watch(taskActionsProvider).overNow(answer);
    final error = errorView(answer, ref.watch(currentLanguageProvider));
    final problem = error == null ? null : error.words ?? texts.screensNowLoadFailed;
    final tryAgain = ArcadeButton(
      id: 'now.retry',
      label: texts.screensNowRetry,
      size: ButtonSize.sm,
      busy: answer.reading,
      focusNode: _focus.key('retry'),
      onPressed: () => ref.read(nowTasksProvider.notifier).tryAgain(),
    );

    final all = lists == null ? const <String, List<TaskItem>>{} : window.over(lists);

    // The filter is there from the start: the people and the rooms are read together with the tasks. Its builder may
    // run without this method, so everything that is watched is watched above.
    return TaskFilters(
      builder: (context, filters) => _page(
        filters,
        all,
        today: lists?.today,
        eyebrow: lists == null ? null : format.longDay(lists.today),
        note: window.note?.words(texts, format),
        problem: problem,
        tryAgain: tryAgain,
      ),
    );
  }

  Widget _page(
    TaskFiltersState filters,
    Map<String, List<TaskItem>> all, {
    required String? today,
    required String? eyebrow,
    required String? note,
    required String? problem,
    required Widget tryAgain,
  }) {
    final texts = context.l10n;
    // The filter only decides about open rows: one in its undo time always shows, so that Undo is there until the end.
    final items = {
      for (final MapEntry(key: section, value: items) in all.entries)
        section: [
          for (final item in items)
            if (item.waiting != null || filters.matches(assignee: item.row.assignee?.id, room: item.row.room?.id)) item,
        ],
    };
    // Today is empty because of the filter when it took a row from Today, or every row from all of Now.
    final emptiedByFilter =
        filters.filter.active &&
        ((all[NowSection.today.name]?.isNotEmpty ?? false) ||
            (all.values.any((items) => items.isNotEmpty) && items.values.every((items) => items.isEmpty)));
    _focus.drawn([
      for (final MapEntry(key: section, value: items) in items.entries)
        (id: section, rows: [for (final item in items) (name: item.row.key, waiting: item.waiting?.action)]),
    ]);

    return ShellPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShellHead(texts.screensNowTitle, eyebrow: eyebrow, sub: texts.screensNowSub),
          _region('actions', note),
          // A later read failed: the list stays, and the reason stands above it.
          _region('now', today == null ? null : problem, action: tryAgain),
          if (today != null) ...[
            FilterPanel(filters, label: texts.filtersLabelNow),
            _Board(
              items,
              today: today,
              focus: _focus,
              empty: emptiedByFilter
                  ? EmptyByFilter(
                      filters,
                      title: texts.screensNowFilteredTitle,
                      text: texts.screensNowFilteredText,
                      icon: ArcadeIcons.house,
                    )
                  : EmptyState(texts.screensNowEmptyTitle, text: texts.screensNowEmptyText, icon: ArcadeIcons.house),
            ),
          ] else if (problem != null)
            EmptyState(problem, action: tryAgain)
          else
            LoadingLine(texts.screensNowLoading, id: 'now'),
        ],
      ),
    );
  }

  Widget _region(String id, String? words, {Widget? action}) => NoteRegion(
    id: id,
    child: words == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(bottom: ArcadeSpace.s4),
            child: Note(words, look: NoteLook.field, action: action),
          ),
  );
}

/// Today, and on the computer what is still open and what has no day beside it. Only Today shows when it is empty.
class _Board extends StatelessWidget {
  const _Board(this.items, {required this.today, required this.focus, required this.empty});

  final Map<String, List<TaskItem>> items;

  /// The household's day.
  final String today;
  final RowFocus focus;

  /// Stands in Today when it has no row.
  final Widget empty;

  @override
  Widget build(BuildContext context) {
    final sections = [
      for (final section in NowSection.values)
        if (items[section.name]! case final rows when rows.isNotEmpty || section == NowSection.today)
          _TaskSection(section, rows, key: ValueKey(section), today: today, focus: focus, empty: empty),
    ];
    Widget column(List<Widget> children) => FocusTraversalGroup(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: ArcadeSpace.s6, children: children),
    );
    if (!context.isComputer) return column(sections);
    // Each column is a whole for the Tab key. By their places alone, the rows of the two would come in turns.
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 44,
      children: [
        Expanded(flex: 135, child: column([sections.first])),
        Expanded(flex: 100, child: column(sections.sublist(1))),
      ],
    );
  }
}

class _TaskSection extends ConsumerWidget {
  const _TaskSection(
    this.section,
    this.items, {
    super.key,
    required this.today,
    required this.focus,
    required this.empty,
  });

  final NowSection section;
  final List<TaskItem> items;
  final String today;
  final RowFocus focus;
  final Widget empty;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    final (id, title, note) = switch (section) {
      NowSection.today => ('today', texts.screensNowTodaySection, ref.watch(formatProvider).weekday(today)),
      NowSection.stillOpen => ('open', texts.screensNowOpenSection, texts.screensNowOpenNote),
      NowSection.anyTime => ('any', texts.screensNowAnySection, texts.screensNowAnyNote),
    };
    return Semantics(
      container: true,
      explicitChildNodes: true,
      identifier: 'section.$id',
      role: SemanticsRole.region,
      label: title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title,
            id: id,
            note: note,
            aroundTitle: (heading) => FocusTarget(node: focus.heading(section.name), child: heading),
          ),
          if (items.isEmpty)
            empty
          else
            RowList(
              children: [
                for (final item in items)
                  _TaskRow(item, key: ValueKey(item.row.key), section: section, today: today, focus: focus),
              ],
            ),
        ],
      ),
    );
  }
}

class _TaskRow extends ConsumerWidget {
  const _TaskRow(this.item, {super.key, required this.section, required this.today, required this.focus});

  final TaskItem item;
  final NowSection section;
  final String today;
  final RowFocus focus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    final format = ref.watch(formatProvider);
    final TaskItem(:row, :waiting) = item;
    final TaskRow(:title, :address) = row;
    final id = row.occurrenceId!;
    final busy = ref.watch(taskActionsProvider.select((asked) => asked.isBusy(id)));
    UndoWindow window() => ref.read(_window.notifier);
    return TaskCard(
      id: id,
      title: title,
      checkLabel: texts.taskCardDoneLabel(title: title),
      status: switch (waiting?.action) {
        TaskAction.complete => TaskCardStatus.donePending,
        TaskAction.discard => TaskCardStatus.discardedPending,
        null => TaskCardStatus.open,
      },
      // Back after Undo while its writes are on their way. In its undo time the row has its own guards.
      busy: waiting == null && busy,
      leaving: waiting?.leaving ?? false,
      onGone: () => window().gone(id),
      // The check only completes. Undo takes that back.
      onCheckedChange: (checked) => checked ? window().done(row, section.name) : null,
      discardLabel: texts.taskCardDiscard,
      discardSemanticLabel: texts.taskCardDiscardLabel(title: title),
      onDiscard: () => window().discard(row, section.name),
      undo: waiting == null
          ? null
          : UndoRow(
              id: id,
              text: waiting.action == TaskAction.complete ? texts.undoDone : texts.undoDiscarded,
              leaves: texts.undoLeaves,
              undoLabel: texts.undoUndo,
              semanticLabel: waiting.action == TaskAction.complete
                  ? texts.undoNameDone(title: title)
                  : texts.undoNameDiscarded(title: title),
              next: switch (waiting.next) {
                final next? => nextOneWords(texts, format, next, today: today),
                null => null,
              },
              focusNode: focus.of(id, RowPart.undo),
              onUndo: () => window().undo(id),
            ),
      checkFocusNode: focus.of(id, RowPart.check),
      titleFocusNode: focus.of(id, RowPart.title),
      discardFocusNode: focus.of(id, RowPart.discard),
      url: address,
      onOpen: () => openEditor(context, address),
      time: switch (row.timeOfDay) {
        final time? => TimePlate(format.time(time.value), semanticLabel: '${texts.timeAt} ${format.time(time.value)}'),
        null => null,
      },
      meta: _line(texts, format),
      chips: [
        if (row.assignee case final member?) ArcadeChip.person(member.name, color: member.colour.mark),
        if (row.place case final place?) ArcadeChip.place(place.name),
      ],
    );
  }

  /// The line under the title: "Since Sat 28 Nov · every week after it's done". It never counts the days.
  String? _line(AppLocalizations texts, Format format) {
    final date = switch (item.row.date) {
      final date? => format.shortDay(date, today: today),
      null => null,
    };
    final since = section == NowSection.stillOpen ? date : null;
    final words = ScheduleWords(texts, format);
    return switch (item.row.schedule) {
      final AfterCompletionSchedule schedule => words.afterCompletion(schedule, since: since),
      final CalendarSchedule schedule => words.calendar(schedule, since: since),
      OneOffSchedule() when since != null => texts.screensNowMetaSince(date: since),
      OneOffSchedule() when section == NowSection.anyTime =>
        date == null ? texts.screensNowMetaWhenever : texts.screensNowMetaBy(date: date),
      OneOffSchedule() => texts.screensNowMetaToday,
      _ => null,
    };
  }
}
