import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/format/days.dart';
import '../../core/format/format.dart';
import '../../core/l10n/l10n.dart';
import '../../design/design.dart';
import '../../shell/places.dart';
import '../../shell/shell.dart';
import 'row_focus.dart';
import 'row_names.dart';
import 'schedule_words.dart';
import 'sticky.dart';
import 'task_actions.dart';
import 'task_filters.dart';
import 'task_row.dart';
import 'task_row_card.dart';
import 'undo_window.dart';
import 'upcoming_calendar.dart';
import 'upcoming_query.dart';

final _window = undoWindowProvider(TaskSurface.upcoming);

/// Upcoming: what is planned for the next five weeks, by date, in the server's dates and the server's order. Only the
/// row of a task's open occurrence can be done or discarded, and then stays in its place for the undo time. Each later
/// date is a plain row.
class UpcomingScreen extends ConsumerStatefulWidget {
  const UpcomingScreen({super.key});

  @override
  ConsumerState<UpcomingScreen> createState() => _UpcomingScreenState();
}

/// A row of a date with its name on the screen, `<date>/<name>`. See [nameRows].
typedef _Named = ({String name, TaskItem item});

class _UpcomingScreenState extends ConsumerState<UpcomingScreen> {
  final _focus = TaskRowFocus();
  final _dates = <String, GlobalKey<_DateState>>{};

  /// The names of the rows as they were last drawn.
  Map<String, DateNames> _names = const {};

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  Map<String, List<_Named>> _named(Map<String, List<TaskItem>> items) {
    final (:names, :after) = nameRows(_names, {
      for (final MapEntry(key: date, value: rows) in items.entries)
        date: [
          for (final TaskItem(:row, :waiting) in rows)
            (taskId: row.taskId, occurrenceId: row.occurrenceId, pending: waiting != null),
        ],
    });
    _names = after;
    return {
      for (final MapEntry(key: date, value: rows) in items.entries)
        date: [for (final (at, item) in rows.indexed) (name: '$date/${names[date]![at]}', item: item)],
    };
  }

  @override
  Widget build(BuildContext context) {
    // Every `watch` is here and none in the builder of the filter: that one runs after this build, when Riverpod has
    // already let go of what this build did not watch. The list would be dropped and read again.
    final texts = context.l10n;
    final answer = ref.watch(upcomingTasksProvider);
    final window = ref.watch(_window);
    ref.listen(_window.select((window) => window.said), (_, said) {
      if (said != null) announce(said.words);
    });
    final format = ref.watch(formatProvider);
    final upcoming = answer.data;
    final lists = ref.watch(taskActionsProvider).overUpcoming(answer);
    void tryAgain() => ref.read(upcomingTasksProvider.notifier).tryAgain();
    final note = window.topNote?.words(texts, format);

    final all = lists == null ? const <String, List<_Named>>{} : _named(window.over(lists));

    return TaskFilters(
      builder: (context, filters) {
        // A date without a row that passes the filter is not there. A row in its undo time always passes.
        final dates = <String, List<_Named>>{};
        for (final MapEntry(key: date, value: rows) in all.entries) {
          final shown = [
            for (final row in rows)
              if (row.item.waiting != null ||
                  row.item.note != null ||
                  filters.matches(assignee: row.item.row.assignee?.id, room: row.item.row.room?.id))
                row,
          ];
          if (shown.isNotEmpty) dates[date] = shown;
        }
        _dates.removeWhere((date, _) => !dates.containsKey(date));
        _focus.drawn([
          for (final MapEntry(key: date, value: rows) in dates.entries)
            (
              id: date,
              rows: [
                for (final (:name, :item) in rows)
                  if (!item.gone) (name: name, waiting: item.waiting?.action),
              ],
            ),
        ]);

        return ShellPage(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ShellHead(
                texts.screensUpcomingTitle,
                eyebrow: upcoming == null ? null : texts.screensUpcomingEyebrow(date: format.longDay(upcoming.from)),
                sub: texts.screensUpcomingSub,
                addOnPhone: true,
              ),
              NoteRegion(
                id: 'actions',
                child: note == null
                    ? null
                    : Padding(
                        padding: const EdgeInsets.only(bottom: ArcadeSpace.s4),
                        child: Note(note, look: NoteLook.field),
                      ),
              ),
              ReadFailedNote(
                id: 'upcoming',
                answer: answer,
                failed: texts.screensUpcomingLoadFailed,
                tryAgain: tryAgain,
              ),
              if (upcoming != null)
                _weeks(context, upcoming, dates, filters, format, filteredOut: all.isNotEmpty && filters.filter.active)
              else
                NotRead(
                  id: 'upcoming',
                  answer: answer,
                  loading: texts.screensUpcomingLoading,
                  failed: texts.screensUpcomingLoadFailed,
                  tryAgain: tryAgain,
                ),
            ],
          ),
        );
      },
    );
  }

  /// The filter and the dates, and on the computer the calendar. [filteredOut]: only the filter can leave no date.
  Widget _weeks(
    BuildContext context,
    Upcoming upcoming,
    Map<String, List<_Named>> dates,
    TaskFiltersState filters,
    Format format, {
    required bool filteredOut,
  }) {
    final texts = context.l10n;
    final Upcoming(:today, :to) = upcoming;
    final Widget list;
    if (dates.isNotEmpty) {
      list = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (at, MapEntry(key: date, value: rows)) in dates.entries.indexed)
            Padding(
              key: ValueKey(date),
              padding: EdgeInsets.only(top: at == 0 ? 0 : 22),
              child: _Date(
                key: _dates.putIfAbsent(date, GlobalKey.new),
                date: date,
                today: today,
                heading: _focus.heading(date),
                rows: [
                  for (final (:name, :item) in rows)
                    TaskRowCard(
                      item,
                      key: ValueKey(name),
                      surface: TaskSurface.upcoming,
                      name: name,
                      group: date,
                      today: today,
                      compact: true,
                      checkLabel: texts.screensUpcomingDoneEarly(title: item.row.title),
                      meta: _line(item.row, texts, format),
                      focus: _focus,
                    ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: ArcadeSpace.s5),
            child: SmallLabel(texts.screensUpcomingEnd(date: format.dayMonth(to, today: today))),
          ),
        ],
      );
    } else if (filteredOut) {
      list = EmptyByFilter(
        filters,
        title: texts.screensUpcomingFilteredTitle,
        text: texts.screensUpcomingFilteredText,
        icon: ArcadeIcons.upcoming,
        page: true,
      );
    } else {
      list = EmptyState(
        texts.screensUpcomingEmptyTitle,
        text: texts.screensUpcomingEmptyText,
        icon: ArcadeIcons.upcoming,
        page: true,
      );
    }

    final computer = context.isComputer;
    final panel = FilterPanel(filters, label: texts.filtersLabelUpcoming, stacked: true);
    if (!computer) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: ArcadeSpace.s5, children: [panel, list]);
    }
    // Each side is a whole for the Tab key and for a reader: by their places, the keys of the left side would come
    // between the rows once it has moved with the page.
    Widget side(double order, Widget child, {String? label}) => FocusTraversalOrder(
      order: NumericFocusOrder(order),
      child: FocusTraversalGroup(
        child: Semantics(
          container: true,
          explicitChildNodes: true,
          sortKey: OrdinalSortKey(order),
          role: label == null ? null : SemanticsRole.region,
          label: label,
          child: child,
        ),
      ),
    );
    return StickyArea(
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 44,
          children: [
            Sticky(
              top: 28,
              child: SizedBox(
                width: 300,
                child: side(
                  0,
                  label: texts.screensUpcomingAsideLabel,
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: ArcadeSpace.s5,
                    children: [
                      panel,
                      UpcomingCalendar(
                        today: today,
                        to: to,
                        // A date that holds only the note about a row that is gone has nothing planned.
                        planned: {
                          for (final MapEntry(key: date, value: rows) in dates.entries)
                            if (rows.any((row) => !row.item.gone)) date,
                        },
                        onJump: (date) => _dates[date]?.currentState?.open(),
                        todayUrl: ShellPlace.now.addressFrom(GoRouterState.of(context).uri),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(child: side(1, list)),
          ],
        ),
      ),
    );
  }
}

/// One date: its tile, its name and how far it is, over its rows. The head stays at the top while the rows are read.
class _Date extends ConsumerStatefulWidget {
  const _Date({super.key, required this.date, required this.today, required this.heading, required this.rows});

  final String date;

  /// The household's day.
  final String today;
  final FocusNode heading;
  final List<Widget> rows;

  @override
  ConsumerState<_Date> createState() => _DateState();
}

class _DateState extends ConsumerState<_Date> {
  /// Brings the date to the top of the window and gives its heading the focus.
  void open() {
    Scrollable.ensureVisible(
      context,
      duration: context.reducedMotion ? Duration.zero : const Duration(milliseconds: 350),
      curve: Curves.easeInOut,
    ).ignore();
    widget.heading.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final texts = context.l10n;
    final format = ref.watch(formatProvider);
    final _Date(:date, :today, :heading, :rows) = widget;
    final tomorrow = date == addDays(today, 1);
    final title = tomorrow ? texts.screensUpcomingTomorrow : format.weekday(date);
    final away = tomorrow ? null : _away(texts, weeksAfter(today, date));
    final sub = away == null
        ? format.weekdayDayMonth(date, today: today)
        : texts.screensUpcomingDayAway(
            date: format.dayMonth(date, today: today),
            away: away,
          );
    final ink = tomorrow ? colors.stateLit : null;
    final margin = context.isWide ? 0.0 : 16.0;

    final tile = ExcludeSemantics(
      child: SizedBox.square(
        dimension: 52,
        child: Face(
          look: FaceLook(face: colors.surfaceCard, edge: ink ?? colors.borderKey),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 3,
                children: [
                  ArcadeText(format.weekdayShort(date).toUpperCase(), style: context.type.pixel(11, height: 1)),
                  ArcadeText('${dayOfMonth(date)}', style: context.type.display(20, color: ink)),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    return PageSection(
      id: date,
      label: '$title $sub',
      child: StickyPart(
        head: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Bleed(
            by: EdgeInsets.symmetric(horizontal: margin),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.surfacePage,
                border: Border(bottom: BorderSide(color: colors.borderLine, width: 2)),
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(margin, context.isComputer ? 14 : 10, margin, 12),
                child: Row(
                  spacing: 12,
                  children: [
                    tile,
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 3,
                        children: [
                          FocusTarget(
                            node: heading,
                            // With its date: "Saturday" alone does not tell two Saturdays apart.
                            child: Semantics(
                              container: true,
                              identifier: 'heading.$date',
                              header: true,
                              headingLevel: 2,
                              label: '$title $sub',
                              excludeSemantics: true,
                              child: Heading(
                                title,
                                look: HeadingLook.h3,
                                level: 0,
                                tint: tomorrow ? Tint.cyan : Tint.none,
                              ),
                            ),
                          ),
                          ExcludeSemantics(child: SmallLabel(sub)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        child: RowList(children: rows),
      ),
    );
  }

  String? _away(AppLocalizations texts, int weeks) => switch (weeks) {
    0 => texts.screensUpcomingThisWeek,
    1 => texts.screensUpcomingNextWeek,
    2 => texts.screensUpcomingInTwoWeeks,
    3 => texts.screensUpcomingInThreeWeeks,
    4 => texts.screensUpcomingInFourWeeks,
    5 => texts.screensUpcomingInFiveWeeks,
    _ => null,
  };
}

/// The line under the title. It never says "Since" or "By": the date is in the heading.
String? _line(TaskRow row, AppLocalizations texts, Format format) {
  final words = ScheduleWords(texts, format);
  return switch (row.schedule) {
    final CalendarSchedule schedule => words.calendar(schedule),
    final AfterCompletionSchedule schedule => words.afterCompletion(schedule),
    OneOffSchedule() => row.deadline ? texts.screensUpcomingMetaDeadline : texts.screensUpcomingMetaOneOff,
    _ => null,
  };
}
