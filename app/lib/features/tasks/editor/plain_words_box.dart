import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/api/server_message.dart';
import '../../../core/format/format.dart';
import '../../../core/household/member_color.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/l10n/language.dart';
import '../../../core/query/query.dart';
import '../../../design/design.dart';
import 'schedule_preview_query.dart';
import 'task_draft.dart';

/// "In plain words": what the server makes of the schedule in the form, or what the schedule still needs. The server
/// words the sentence and gives the dates; nothing is worked out here.
class PlainWordsBox extends ConsumerStatefulWidget {
  const PlainWordsBox({
    super.key,
    required this.taskId,
    required this.draft,
    required this.today,
    required this.person,
    required this.places,
  });

  /// Null for a new task.
  final String? taskId;

  /// As it would be saved.
  final Draft draft;
  final String today;
  final ListedMember? person;
  final List<Place> places;

  @override
  ConsumerState<PlainWordsBox> createState() => _PlainWordsBoxState();
}

class _PlainWordsBoxState extends ConsumerState<PlainWordsBox> {
  @override
  void initState() {
    super.initState();
    _ask();
  }

  @override
  void didUpdateWidget(PlainWordsBox old) {
    super.didUpdateWidget(old);
    _ask();
  }

  /// After the frame, because a provider may not change while widgets are being built.
  void _ask() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    final PlainWordsBox(:draft, :today, :taskId) = widget;
    final schedule = draft.missesTime ? null : draft.schedule(today);
    ref
        .read(plainScheduleProvider(taskId).notifier)
        .ask(
          schedule == null
              ? null
              : PreviewQuestion(schedule: schedule, policy: draft.policy, time: draft.time, today: today),
        );
  });

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final format = ref.watch(formatProvider);
    final answer = ref.watch(plainScheduleProvider(widget.taskId));
    final error = errorView(answer, ref.watch(currentLanguageProvider));
    final PlainWordsBox(:draft, :today) = widget;
    final label = texts.schedulePlainLabel;
    final extra = _Facts(draft: draft, person: widget.person, places: widget.places);

    if (draft.missesTime || draft.problem(today) != null) {
      if (!draft.missesTime && draft.problem(today) == ScheduleProblem.weekdays) {
        return SchedulePlain(
          label: label,
          sentence: texts.screensEditorNoteWeekdays,
          datesLabel: texts.schedulePlainNextDates,
          more: texts.screensEditorPickWeekdayDates,
          extra: extra,
        );
      }
      return SchedulePlain.waiting(
        label: label,
        message: _missing(texts),
        isEcho: !draft.missesTime && draft.isLastDoneLate(today),
        extra: extra,
      );
    }
    if (error != null) {
      final message = error.words ?? texts.schedulePlainUnavailable;
      return refusalOfStart(draft, answer) == null
          ? SchedulePlain.problem(label: label, message: message, extra: extra)
          : SchedulePlain.waiting(label: label, message: message, isEcho: true, extra: extra);
    }
    final words = answer.data;
    if (words == null) return SchedulePlain.waiting(label: label, message: texts.schedulePlainLoading, extra: extra);
    final (:schedule, :preview) = words;
    final dates = preview.nextDates;
    // A series that repeats after completion and has no next date has ended. The server's note is about a next one.
    final ended = schedule is AfterCompletionInput && dates.isEmpty;
    final note = ended ? null : preview.note;
    return SchedulePlain(
      label: label,
      sentence: preview.sentence,
      note: note == null || note.isEmpty ? null : note,
      datesLabel: dates.isEmpty && !ended && schedule is! CalendarSchedule ? null : texts.schedulePlainNextDates,
      dates: [
        for (final day in dates)
          NextDate(
            weekday: format.weekdayShort(day),
            date: format.shortDayMonthYear(day),
            semanticDate: format.longDay(day),
            today: day == today ? texts.schedulePlainToday : null,
          ),
      ],
      more: switch (schedule) {
        CalendarSchedule() when dates.isEmpty => texts.schedulePlainNoDatesLeft,
        CalendarSchedule() || AfterCompletionInput() when dates.length < 3 => texts.schedulePlainThenEnds,
        AfterCompletionInput() => texts.schedulePlainAfterAssumption,
        _ => null,
      },
      extra: extra,
    );
  }

  String _missing(AppLocalizations texts) {
    final PlainWordsBox(:draft, :today) = widget;
    if (draft.missesTime) return texts.screensEditorNoteTime;
    if (draft.isLastDoneLate(today)) return texts.screensEditorNoteLastDone;
    return switch (draft.problem(today)) {
      ScheduleProblem.lastDone => texts.screensEditorPickLastDone,
      ScheduleProblem.date => texts.screensEditorPickDay,
      ScheduleProblem.end => texts.screensEditorNoteEnd,
      ScheduleProblem.day => texts.screensEditorNoteDay(min: '$dayMin', max: '$dayMax'),
      _ => texts.screensEditorPickRule,
    };
  }
}

/// The server's words about "Last done", or about the end of a task that is counted from it, when the preview was refused
/// for that. The form shows them at the field ([ServerMessage.field]) without a press on Save.
ServerMessage? refusalOfStart(Draft draft, Answer<PlainWords> preview) => switch (preview.failure) {
  final ServerMessage refusal
      when draft.usesLastDone &&
          refusal.code == 'invalid_schedule' &&
          const {'afterCompletion.lastDone', 'afterCompletion.end'}.contains(refusal.field) =>
    refusal,
  _ => null,
};

/// What happens if the day passes, who and where.
class _Facts extends StatelessWidget {
  const _Facts({required this.draft, required this.person, required this.places});

  final Draft draft;
  final ListedMember? person;
  final List<Place> places;

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    Widget fact(String name, Widget value) => SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [SmallLabel(name), value],
      ),
    );
    return Column(
      spacing: 10,
      children: [
        if (draft.hasDay)
          fact(
            texts.screensEditorPolicyPanel,
            ArcadeText(
              draft.policy == MissPolicy.autoDiscard ? texts.screensEditorFactDrops : texts.screensEditorFactStays,
              style: context.type.bodyStrong,
            ),
          ),
        fact(texts.screensEditorFactPerson, switch (person) {
          final person? => ArcadeChip.person(person.name, color: person.colour.mark),
          null => ArcadeChip.none(texts.chipNobody),
        }),
        fact(
          texts.screensEditorFactPlaces,
          places.isEmpty
              ? ArcadeChip.none(texts.chipNoPlace)
              : Wrap(spacing: 6, runSpacing: 6, children: [for (final place in places) ArcadeChip.place(place.name)]),
        ),
      ],
    );
  }
}
