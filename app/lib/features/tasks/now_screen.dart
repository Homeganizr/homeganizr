import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/format/format.dart';
import '../../core/household/member_color.dart';
import '../../core/l10n/l10n.dart';
import '../../core/l10n/language.dart';
import '../../core/query/query.dart';
import '../../design/design.dart';
import '../../shell/shell.dart';
import 'now_query.dart';
import 'schedule_words.dart';

/// Now: what the household has to do, in the server's three lists and the server's order.
class NowScreen extends ConsumerWidget {
  const NowScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    final answer = ref.watch(nowTasksProvider);
    final format = ref.watch(formatProvider);
    final now = answer.data;
    final error = errorView(answer, ref.watch(currentLanguageProvider));
    final problem = error == null ? null : error.words ?? texts.screensNowLoadFailed;
    final tryAgain = ArcadeButton(
      id: 'now.retry',
      label: texts.screensNowRetry,
      size: ButtonSize.sm,
      busy: answer.reading,
      onPressed: () => ref.read(nowTasksProvider.notifier).tryAgain(),
    );

    return ShellPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShellHead(
            texts.screensNowTitle,
            eyebrow: now == null ? null : format.longDay(now.today),
            sub: texts.screensNowSub,
          ),
          // A later read failed: the list stays, and the reason stands above it.
          NoteRegion(
            id: 'now',
            child: problem == null || now == null
                ? null
                : Padding(
                    padding: const EdgeInsets.only(bottom: ArcadeSpace.s4),
                    child: Note(problem, look: NoteLook.field, action: tryAgain),
                  ),
          ),
          if (now != null)
            _Board(now)
          else if (problem != null)
            EmptyState(problem, action: tryAgain)
          else
            LoadingLine(texts.screensNowLoading, id: 'now'),
        ],
      ),
    );
  }
}

enum _Section { today, stillOpen, anyTime }

/// Today, and on the computer what is still open and what has no day beside it. Only Today shows when it is empty.
class _Board extends StatelessWidget {
  const _Board(this.now);

  final Now now;

  @override
  Widget build(BuildContext context) {
    final rest = [
      if (now.stillOpen.isNotEmpty) _TaskSection(_Section.stillOpen, now.stillOpen, today: now.today),
      if (now.anyTime.isNotEmpty) _TaskSection(_Section.anyTime, now.anyTime, today: now.today),
    ];
    final today = _TaskSection(_Section.today, now.dueToday, today: now.today);
    if (!context.isComputer) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: ArcadeSpace.s6,
        children: [today, ...rest],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 44,
      children: [
        Expanded(flex: 135, child: today),
        Expanded(
          flex: 100,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: ArcadeSpace.s6, children: rest),
        ),
      ],
    );
  }
}

class _TaskSection extends ConsumerWidget {
  const _TaskSection(this.section, this.entries, {required this.today});

  final _Section section;
  final List<NowEntry> entries;

  /// The household's day.
  final String today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    final (id, title, note) = switch (section) {
      _Section.today => ('today', texts.screensNowTodaySection, ref.watch(formatProvider).weekday(today)),
      _Section.stillOpen => ('open', texts.screensNowOpenSection, texts.screensNowOpenNote),
      _Section.anyTime => ('any', texts.screensNowAnySection, texts.screensNowAnyNote),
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
          SectionHeader(title, id: id, note: note),
          if (entries.isEmpty)
            EmptyState(texts.screensNowEmptyTitle, text: texts.screensNowEmptyText, icon: ArcadeIcons.house)
          else
            RowList(
              children: [
                for (final entry in entries)
                  _TaskRow(entry, key: ValueKey(entry.occurrenceId), section: section, today: today),
              ],
            ),
        ],
      ),
    );
  }
}

/// One task. It has no check and no Discard yet: `plain` keeps the room of the check.
class _TaskRow extends ConsumerWidget {
  const _TaskRow(this.entry, {super.key, required this.section, required this.today});

  final NowEntry entry;
  final _Section section;
  final String today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    final format = ref.watch(formatProvider);
    final address = '/tasks/${entry.taskId}';
    return TaskCard(
      id: entry.occurrenceId,
      title: entry.title,
      checkLabel: texts.taskCardDoneLabel(title: entry.title),
      plain: true,
      url: address,
      onOpen: () => context.go(address),
      time: switch (entry.timeOfDay) {
        final time? => TimePlate(format.time(time.value), semanticLabel: '${texts.timeAt} ${format.time(time.value)}'),
        null => null,
      },
      meta: _line(texts, format),
      chips: [
        if (entry.assignee case final member?) ArcadeChip.person(member.name, color: member.colour.mark),
        if (entry.place case final place?) ArcadeChip.place(place.name),
      ],
    );
  }

  /// The line under the title: "Since Sat 28 Nov · every week after it's done". It never counts the days.
  String? _line(AppLocalizations texts, Format format) {
    final date = switch (entry.date) {
      final date? => format.shortDay(date, today: today),
      null => null,
    };
    final since = section == _Section.stillOpen ? date : null;
    final words = ScheduleWords(texts, format);
    return switch (entry.schedule) {
      final AfterCompletionSchedule schedule => words.afterCompletion(schedule, since: since),
      final CalendarSchedule schedule => words.calendar(schedule, since: since),
      OneOffSchedule() when since != null => texts.screensNowMetaSince(date: since),
      OneOffSchedule() when section == _Section.anyTime =>
        date == null ? texts.screensNowMetaWhenever : texts.screensNowMetaBy(date: date),
      OneOffSchedule() => texts.screensNowMetaToday,
      _ => null,
    };
  }
}
