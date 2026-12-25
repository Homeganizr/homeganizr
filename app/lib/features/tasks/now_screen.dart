import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/format/format.dart';
import '../../core/l10n/l10n.dart';
import '../../core/query/changes.dart';
import '../../core/query/query.dart';
import '../../design/design.dart';
import '../../shell/shell.dart';
import 'now_query.dart';
import 'row_focus.dart';
import 'schedule_words.dart';
import 'task_actions.dart';
import 'task_filters.dart';
import 'task_row.dart';
import 'task_row_card.dart';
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
  final _focus = TaskRowFocus();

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
    final answer = ref.watch(nowTasksProvider).withChanges(ref.watch(nowChangesProvider));
    final window = ref.watch(_window);
    ref.listen(_window.select((window) => window.said), (_, said) {
      if (said != null) announce(said.words);
    });
    final format = ref.watch(formatProvider);
    final lists = ref.watch(taskActionsProvider).overNow(answer);
    void tryAgain() => ref.read(nowTasksProvider.notifier).tryAgain();

    final all = lists == null ? const <String, List<TaskItem>>{} : window.over(lists);

    // The filter is there from the start: the people and the rooms are read together with the tasks. Its builder may
    // run without this method, so everything that is watched is watched above.
    return TaskFilters(
      builder: (context, filters) => _page(
        filters,
        all,
        today: lists?.today,
        eyebrow: lists == null ? null : format.longDay(lists.today),
        note: window.topNote?.words(texts, format),
        answer: answer,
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
    required Answer<Now> answer,
    required VoidCallback tryAgain,
  }) {
    final texts = context.l10n;
    // The filter only decides about open rows: one in its undo time always shows, so that Undo is there until the end.
    final items = {
      for (final MapEntry(key: section, value: items) in all.entries)
        section: [
          for (final item in items)
            if (item.waiting != null ||
                item.note != null ||
                filters.matches(assignee: item.row.assignee?.id, room: item.row.room?.id))
              item,
        ],
    };
    // Today is empty because of the filter when it took a row from Today, or every row from all of Now.
    final emptiedByFilter =
        filters.filter.active &&
        ((all[NowSection.today.name]?.isNotEmpty ?? false) ||
            (all.values.any((items) => items.isNotEmpty) && items.values.every((items) => items.isEmpty)));
    _focus.drawn([
      for (final MapEntry(key: section, value: items) in items.entries)
        (
          id: section,
          rows: [
            for (final item in items)
              if (!item.gone) (name: item.row.key, waiting: item.waiting?.action),
          ],
        ),
    ]);

    return ShellPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShellHead(texts.screensNowTitle, eyebrow: eyebrow, sub: texts.screensNowSub, addOnPhone: true),
          NoteRegion(
            id: 'actions',
            child: note == null
                ? null
                : Padding(
                    padding: const EdgeInsets.only(bottom: ArcadeSpace.s4),
                    child: Note(note, look: NoteLook.field),
                  ),
          ),
          ReadFailedNote(id: 'now', answer: answer, failed: texts.screensNowLoadFailed, tryAgain: tryAgain),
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
          ] else
            NotRead(
              id: 'now',
              answer: answer,
              loading: texts.screensNowLoading,
              failed: texts.screensNowLoadFailed,
              tryAgain: tryAgain,
            ),
        ],
      ),
    );
  }
}

/// Today, and on the computer what is still open and what has no day beside it. Only Today shows when it is empty.
class _Board extends StatelessWidget {
  const _Board(this.items, {required this.today, required this.focus, required this.empty});

  final Map<String, List<TaskItem>> items;

  /// The household's day.
  final String today;
  final TaskRowFocus focus;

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
  final TaskRowFocus focus;
  final Widget empty;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    final format = ref.watch(formatProvider);
    final (id, title, note) = switch (section) {
      NowSection.today => ('today', texts.screensNowTodaySection, format.weekday(today)),
      NowSection.stillOpen => ('open', texts.screensNowOpenSection, texts.screensNowOpenNote),
      NowSection.anyTime => ('any', texts.screensNowAnySection, texts.screensNowAnyNote),
    };
    return PageSection(
      id: id,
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
                  TaskRowCard(
                    item,
                    key: ValueKey(item.row.key),
                    surface: TaskSurface.now,
                    name: item.row.key,
                    group: section.name,
                    today: today,
                    checkLabel: texts.taskCardDoneLabel(title: item.row.title),
                    meta: _line(item.row, texts, format),
                    focus: focus,
                  ),
              ],
            ),
        ],
      ),
    );
  }

  /// The line under the title: "Since Sat 28 Nov · every week after it's done". It never counts the days.
  String? _line(TaskRow row, AppLocalizations texts, Format format) {
    final date = switch (row.date) {
      final date? => format.shortDay(date, today: today),
      null => null,
    };
    final since = section == NowSection.stillOpen ? date : null;
    final words = ScheduleWords(texts, format);
    return switch (row.schedule) {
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
