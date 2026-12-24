import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/format/days.dart';
import '../../core/format/format.dart';
import '../../core/household/member_color.dart';
import '../../core/l10n/l10n.dart';
import '../../core/l10n/language.dart';
import '../../core/query/query.dart';
import '../../design/design.dart';
import '../../shell/places.dart';
import '../../shell/shell.dart';
import 'row_names.dart';
import 'schedule_words.dart';
import 'sticky.dart';
import 'upcoming_calendar.dart';
import 'upcoming_query.dart';

/// Upcoming: what is planned for the next five weeks, by date, in the server's dates and the server's order. Only the
/// row of a task's open occurrence has a check and Discard; each later date is a plain row.
class UpcomingScreen extends ConsumerWidget {
  const UpcomingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    final answer = ref.watch(upcomingTasksProvider);
    final format = ref.watch(formatProvider);
    final upcoming = answer.data;
    final error = errorView(answer, ref.watch(currentLanguageProvider));
    final problem = error == null ? null : error.words ?? texts.screensUpcomingLoadFailed;
    final tryAgain = ArcadeButton(
      id: 'upcoming.retry',
      label: texts.screensNowRetry,
      size: ButtonSize.sm,
      busy: answer.reading,
      onPressed: () => ref.read(upcomingTasksProvider.notifier).tryAgain(),
    );

    return ShellPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShellHead(
            texts.screensUpcomingTitle,
            eyebrow: upcoming == null ? null : texts.screensUpcomingEyebrow(date: format.longDay(upcoming.from)),
            sub: texts.screensUpcomingSub,
          ),
          // A later read failed: the list stays, and the reason stands above it.
          NoteRegion(
            id: 'upcoming',
            child: problem == null || upcoming == null
                ? null
                : Padding(
                    padding: const EdgeInsets.only(bottom: ArcadeSpace.s4),
                    child: Note(problem, look: NoteLook.field, action: tryAgain),
                  ),
          ),
          if (upcoming != null)
            _Weeks(upcoming)
          else if (problem != null)
            EmptyState(problem, action: tryAgain)
          else
            LoadingLine(texts.screensUpcomingLoading, id: 'upcoming'),
        ],
      ),
    );
  }
}

/// The dates that have something planned, and on the computer the calendar beside them.
class _Weeks extends ConsumerStatefulWidget {
  const _Weeks(this.upcoming);

  final Upcoming upcoming;

  @override
  ConsumerState<_Weeks> createState() => _WeeksState();
}

class _WeeksState extends ConsumerState<_Weeks> {
  final _dates = <String, GlobalKey<_DateState>>{};
  late var _named = nameRows(const {}, _rowsOf(widget.upcoming));

  static Map<String, List<NamedRow>> _rowsOf(Upcoming upcoming) => {
    for (final day in upcoming.days)
      day.date: [
        for (final entry in day.entries) (taskId: entry.taskId, occurrenceId: entry.occurrenceId, pending: false),
      ],
  };

  @override
  void didUpdateWidget(_Weeks old) {
    super.didUpdateWidget(old);
    if (old.upcoming != widget.upcoming) _named = nameRows(_named.after, _rowsOf(widget.upcoming));
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final Upcoming(:today, :to, :days) = widget.upcoming;
    final tasks = {for (final task in widget.upcoming.tasks) task.id: task};
    final planned = [
      for (final day in days)
        if (day.entries.isNotEmpty) day,
    ];
    _dates.removeWhere((date, _) => !planned.any((day) => day.date == date));

    final list = planned.isEmpty
        ? EmptyState(
            texts.screensUpcomingEmptyTitle,
            text: texts.screensUpcomingEmptyText,
            icon: ArcadeIcons.upcoming,
            page: true,
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (at, day) in planned.indexed)
                Padding(
                  key: ValueKey(day.date),
                  padding: EdgeInsets.only(top: at == 0 ? 0 : 22),
                  child: _Date(
                    key: _dates.putIfAbsent(day.date, GlobalKey.new),
                    date: day.date,
                    today: today,
                    rows: [
                      for (final (row, entry) in day.entries.indexed)
                        if (tasks[entry.taskId] case final task?)
                          _TaskRow(
                            entry,
                            task: task,
                            key: ValueKey(_named.names[day.date]![row]),
                            id: '${day.date}/${_named.names[day.date]![row]}',
                          ),
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(top: ArcadeSpace.s5),
                child: SmallLabel(texts.screensUpcomingEnd(date: ref.watch(formatProvider).dayMonth(to, today: today))),
              ),
            ],
          );

    if (!context.isComputer) return list;
    // Each side is a whole for the Tab key and for a reader: by their places, the calendar's keys would come between the
    // rows once it has moved with the page.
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
            SizedBox(
              width: 300,
              child: side(
                0,
                label: texts.screensUpcomingAsideLabel,
                Sticky(
                  top: 28,
                  child: UpcomingCalendar(
                    today: today,
                    to: to,
                    planned: {for (final day in planned) day.date},
                    onJump: (date) => _dates[date]?.currentState?.open(),
                    todayUrl: ShellPlace.now.addressFrom(GoRouterState.of(context).uri),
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
  const _Date({super.key, required this.date, required this.today, required this.rows});

  final String date;

  /// The household's day.
  final String today;
  final List<Widget> rows;

  @override
  ConsumerState<_Date> createState() => _DateState();
}

class _DateState extends ConsumerState<_Date> {
  late final _heading = FocusNode(debugLabel: 'date ${widget.date}', skipTraversal: true);

  @override
  void dispose() {
    _heading.dispose();
    super.dispose();
  }

  /// Brings the date to the top of the window and gives its heading the focus.
  void open() {
    Scrollable.ensureVisible(
      context,
      duration: context.reducedMotion ? Duration.zero : const Duration(milliseconds: 350),
      curve: Curves.easeInOut,
    ).ignore();
    _heading.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final texts = context.l10n;
    final format = ref.watch(formatProvider);
    final _Date(:date, :today, :rows) = widget;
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

    return Semantics(
      container: true,
      explicitChildNodes: true,
      identifier: 'section.$date',
      role: SemanticsRole.region,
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
                            node: _heading,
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

class _TaskRow extends ConsumerWidget {
  const _TaskRow(this.entry, {super.key, required this.task, required this.id});

  final UpcomingEntry entry;
  final UpcomingTask task;

  /// Its date and its name on that date: a task is on several dates.
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    final format = ref.watch(formatProvider);
    final address = '/tasks/${task.id}';
    final actionable = entry.actionable && entry.occurrenceId != null;
    return TaskCard(
      id: id,
      compact: true,
      title: task.title,
      checkLabel: texts.screensUpcomingDoneEarly(title: task.title),
      plain: !actionable,
      discardLabel: actionable ? texts.taskCardDiscard : null,
      discardSemanticLabel: actionable ? texts.taskCardDiscardLabel(title: task.title) : null,
      onDiscard: actionable ? () {} : null,
      url: address,
      onOpen: () => context.go(address),
      time: switch (task.timeOfDay) {
        final time? => TimePlate(format.time(time.value), semanticLabel: '${texts.timeAt} ${format.time(time.value)}'),
        null => null,
      },
      meta: _line(texts, format),
      chips: [
        if (task.assignee case final member?) ArcadeChip.person(member.name, color: member.colour.mark),
        if (task.place case final place?) ArcadeChip.place(place.name),
      ],
    );
  }

  /// The line under the title. It never says "Since" or "By": the date is in the heading.
  String? _line(AppLocalizations texts, Format format) {
    final words = ScheduleWords(texts, format);
    return switch (task.schedule) {
      final CalendarSchedule schedule => words.calendar(schedule),
      final AfterCompletionSchedule schedule => words.afterCompletion(schedule),
      OneOffSchedule() => entry.deadline ? texts.screensUpcomingMetaDeadline : texts.screensUpcomingMetaOneOff,
      _ => null,
    };
  }
}
