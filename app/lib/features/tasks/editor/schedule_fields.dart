import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/format/format.dart';
import '../../../core/l10n/l10n.dart';
import '../../../design/design.dart';
import '../../../shell/shell.dart';
import '../schedule_words.dart';
import 'editor_parts.dart';
import 'form_scope.dart';
import 'task_draft.dart';
import 'task_form.dart';

/// "When": the kind of schedule, and under it the fields of that kind, the time and the end.
class ScheduleFields extends StatelessWidget {
  const ScheduleFields({super.key});

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final scope = FormScope.of(context);
    final FormScope(:form, :draft) = scope;
    return FormStack(
      children: [
        OptionCards(
          id: 'kind',
          legend: texts.screensEditorKindLegend,
          busy: form.busy,
          value: draft.kind.name,
          options: [
            OptionCard(Kind.oneOff.name, title: texts.screensEditorKindOneOff, text: texts.screensEditorKindOneOffText),
            OptionCard(
              Kind.afterCompletion.name,
              title: texts.screensEditorKindAfter,
              text: texts.screensEditorKindAfterText,
            ),
            OptionCard(
              Kind.calendar.name,
              title: texts.screensEditorKindCalendar,
              text: texts.screensEditorKindCalendarText,
            ),
          ],
          onChanged: (kind) => form.change((draft) => draft.copyWith(kind: Kind.values.byName(kind))),
        ),
        Ruled(
          child: switch (draft.kind) {
            Kind.oneOff => const _OneOffFields(),
            Kind.afterCompletion => const _AfterCompletionFields(),
            Kind.calendar => const _CalendarFields(),
          },
        ),
        if (draft.hasDay) const Ruled(child: _TimeOfDay()),
        if (draft.kind != Kind.oneOff) const Ruled(child: _Ending()),
      ],
    );
  }
}

class _OneOffFields extends StatelessWidget {
  const _OneOffFields();

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final FormScope(:form, :draft) = FormScope.of(context);
    return FormStack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: [
            ExcludeSemantics(child: ArcadeText(texts.screensEditorDateChoice, style: context.type.fieldLabel)),
            SegmentedControl(
              id: 'mode',
              legend: texts.screensEditorDateChoice,
              hideLegend: true,
              busy: form.busy,
              value: draft.mode.name,
              options: [
                SegmentedOption(DateMode.scheduledDay.name, texts.screensEditorOnDay),
                SegmentedOption(DateMode.deadline.name, texts.screensEditorByDeadline),
                SegmentedOption(DateMode.noDate.name, texts.screensEditorNoDate),
              ],
              onChanged: (mode) => form.change((draft) => draft.copyWith(mode: DateMode.values.byName(mode))),
            ),
          ],
        ),
        if (draft.mode != DateMode.noDate)
          _DayField(
            EditorField.date,
            label: draft.mode == DateMode.deadline ? texts.screensEditorDeadline : texts.screensEditorScheduledDay,
            value: draft.date,
            edit: (draft, day) => draft.copyWith(date: day),
          ),
      ],
    );
  }
}

class _AfterCompletionFields extends StatelessWidget {
  const _AfterCompletionFields();

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final scope = FormScope.of(context);
    final FormScope(:form, :draft) = scope;
    return FormStack(
      children: [
        _WithNotes(
          const [EditorField.every],
          child: RuleLine(
            label: texts.screensEditorRuleLegend,
            children: [
              _word(context, texts.screensEditorEvery),
              _CountField(
                EditorField.every,
                label: texts.screensEditorEveryLabel,
                value: draft.every,
                min: everyMin,
                max: everyMax,
                edit: (draft, every) => draft.copyWith(every: every),
              ),
              _UnitSelect(
                value: draft.unit,
                count: _countOf(draft.every),
                edit: (draft, unit) => draft.copyWith(unit: unit),
              ),
              _word(context, texts.screensEditorAfterDone),
            ],
          ),
        ),
        if (scope.isNew)
          SegmentedControl(
            id: 'start',
            legend: texts.screensEditorAfterStart,
            small: true,
            busy: form.busy,
            value: draft.afterStart.name,
            options: [
              SegmentedOption(AfterStart.firstDue.name, texts.screensEditorFirstDue),
              SegmentedOption(AfterStart.lastDone.name, texts.screensEditorLastDone),
            ],
            onChanged: (start) => form.change((draft) => draft.copyWith(afterStart: AfterStart.values.byName(start))),
          ),
        if (draft.usesLastDone)
          _DayField(
            EditorField.lastDone,
            key: const ValueKey(EditorField.lastDone),
            label: texts.screensEditorLastDone,
            hint: texts.screensEditorLastDoneHint,
            value: draft.lastDone,
            edit: (draft, day) => draft.copyWith(lastDone: day),
          )
        else
          _DayField(
            EditorField.firstDue,
            key: const ValueKey(EditorField.firstDue),
            label: texts.screensEditorFirstDue,
            hint: texts.screensEditorFirstDueHint,
            value: draft.firstDue,
            edit: (draft, day) => draft.copyWith(firstDue: day),
          ),
      ],
    );
  }
}

class _CalendarFields extends ConsumerWidget {
  const _CalendarFields();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    final scope = FormScope.of(context);
    final FormScope(:form, :draft) = scope;
    final format = ref.watch(formatProvider);
    final count = _countOf(draft.calEvery);
    _CountField every(String label) => _CountField(
      EditorField.every,
      label: label,
      value: draft.calEvery,
      min: everyMin,
      max: everyMax,
      edit: (draft, every) => draft.copyWith(calEvery: every),
    );
    final months = [
      _word(context, texts.screensEditorOfTheMonthEvery(count: count)),
      every(texts.screensEditorEveryMonthsLabel),
      _word(context, texts.screensEditorUnitMonths(count: count)),
    ];
    final rule = RuleLine(
      label: texts.screensEditorRuleLegend,
      children: switch (draft.pattern) {
        Pattern.interval => [
          _word(
            context,
            draft.calUnit == IntervalUnit.weeks
                ? texts.screensEditorEveryCalendarWeeks(count: count)
                : texts.screensEditorEveryCalendar(count: count),
          ),
          every(texts.screensEditorEveryLabel),
          _UnitSelect(
            value: draft.calUnit,
            count: count,
            edit: (draft, unit) => draft.copyWith(calUnit: unit),
          ),
        ],
        Pattern.weekdays => [
          _word(context, texts.screensEditorEveryCalendarWeeks(count: count)),
          every(texts.screensEditorEveryWeeksLabel),
          _word(context, texts.screensEditorUnitWeeks(count: count)),
        ],
        Pattern.dayOfMonth => [
          _word(context, texts.screensEditorDayOfMonthLead),
          _CountField(
            EditorField.day,
            label: texts.screensEditorDayLabel,
            value: draft.day,
            min: dayMin,
            max: dayMax,
            edit: (draft, day) => draft.copyWith(day: day),
          ),
          ...months,
        ],
        Pattern.nthWeekday => [
          _word(context, texts.screensEditorTheWord),
          ArcadeSelect(
            id: 'ordinal',
            label: texts.screensEditorOrdinalLabel,
            busy: form.busy,
            value: draft.ordinal.toJson(),
            options: [
              for (final (ordinal, name) in [
                (NthWeekdayRuleOrdinal.first, texts.calendarOrdinalFirst),
                (NthWeekdayRuleOrdinal.second, texts.calendarOrdinalSecond),
                (NthWeekdayRuleOrdinal.third, texts.calendarOrdinalThird),
                (NthWeekdayRuleOrdinal.fourth, texts.calendarOrdinalFourth),
                (NthWeekdayRuleOrdinal.last, texts.calendarOrdinalLast),
              ])
                SelectOption(ordinal.toJson(), name),
            ],
            onChanged: (ordinal) =>
                form.change((draft) => draft.copyWith(ordinal: NthWeekdayRuleOrdinal.fromJson(ordinal))),
          ),
          ArcadeSelect(
            id: 'weekday',
            label: texts.screensEditorWeekdayLabel,
            busy: form.busy,
            value: draft.weekday.toJson(),
            options: [for (final (index, day) in weekdays.indexed) SelectOption(day.toJson(), format.weekdayAt(index))],
            onChanged: (day) => form.change((draft) => draft.copyWith(weekday: Weekday.fromJson(day))),
          ),
          ...months,
        ],
      },
    );
    return FormStack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            ExcludeSemantics(child: ArcadeText(texts.screensEditorPatternLabel, style: context.type.fieldLabel)),
            ArcadeSelect(
              id: 'pattern',
              label: texts.screensEditorPatternLabel,
              block: true,
              busy: form.busy,
              focusNode: scope.node(EditorField.rule),
              value: draft.pattern.name,
              options: [
                SelectOption(Pattern.interval.name, texts.screensEditorPatternInterval),
                SelectOption(Pattern.weekdays.name, texts.screensEditorPatternWeekdays),
                SelectOption(Pattern.dayOfMonth.name, texts.screensEditorPatternDayOfMonth),
                SelectOption(Pattern.nthWeekday.name, texts.screensEditorPatternNth),
              ],
              onChanged: (pattern) => form.change((draft) => draft.copyWith(pattern: Pattern.values.byName(pattern))),
            ),
          ],
        ),
        _WithNotes(
          const [EditorField.every, EditorField.day, EditorField.rule],
          child: draft.pattern != Pattern.weekdays
              ? rule
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FocusInside(
                      node: scope.node(EditorField.weekdays),
                      child: SegmentedControl.multiple(
                        id: 'weekdays',
                        legend: texts.screensEditorWeekdaysLegend,
                        hideLegend: true,
                        look: SegmentedLook.days,
                        busy: form.busy,
                        values: {for (final day in draft.chosenDays) day.toJson()},
                        options: [
                          for (final (index, day) in weekdays.indexed)
                            SegmentedOption(
                              day.toJson(),
                              format.weekdayKey(index),
                              semanticLabel: format.weekdayAt(index),
                            ),
                        ],
                        onValuesChanged: (days) {
                          // The keys give every chosen day as last drawn. Only the day that was pressed changes.
                          final chosen = {for (final day in days) Weekday.fromJson(day)};
                          final on = chosen.difference(draft.chosenDays);
                          final off = draft.chosenDays.difference(chosen);
                          form.change((now) => now.copyWith(chosenDays: now.chosenDays.union(on).difference(off)));
                        },
                      ),
                    ),
                    FieldNote('weekdays', scope.problem(context, EditorField.weekdays)),
                    const SizedBox(height: 6),
                    rule,
                  ],
                ),
        ),
        _DayField(
          EditorField.from,
          label: texts.screensEditorCountedFrom,
          hint: switch ((draft.pattern, draft.calUnit)) {
            (Pattern.interval, IntervalUnit.days) => texts.screensEditorCountedFromHintDays,
            (Pattern.interval, IntervalUnit.years) => texts.screensEditorCountedFromHintYears,
            (Pattern.interval, IntervalUnit.weeks) || (Pattern.weekdays, _) => texts.screensEditorCountedFromHintWeeks,
            _ => texts.screensEditorCountedFromHintMonths,
          },
          value: draft.calFrom,
          edit: (draft, day) => draft.copyWith(calFrom: day),
        ),
      ],
    );
  }
}

class _TimeOfDay extends ConsumerWidget {
  const _TimeOfDay();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    final scope = FormScope.of(context);
    final FormScope(:form, :draft) = scope;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RuleLine(
          spacing: 20,
          children: [
            ArcadeToggle(
              id: 'time',
              label: texts.screensEditorAtSetTime,
              value: draft.hasTime,
              busy: form.busy,
              onChanged: (on) => form.change((draft) => draft.copyWith(hasTime: on)),
            ),
            if (draft.hasTime)
              ArcadeTimeField(
                id: 'time',
                label: texts.screensEditorTimeOfDay,
                hideLabel: true,
                words: timeWords(context, ref.watch(formatProvider)),
                busy: form.busy,
                focusNode: scope.node(EditorField.time),
                invalidBecause: scope.problem(context, EditorField.time),
                value: draft.timeOfDay.isEmpty ? null : draft.timeOfDay,
                onChanged: (time) => form.change((draft) => draft.copyWith(timeOfDay: time ?? '')),
                onSubmitted: () => scope.sendFrom(EditorField.time),
              ),
          ],
        ),
        const SizedBox(height: ArcadeSpace.s4),
        ArcadeText(texts.screensEditorTimeHint, style: context.type.small),
        FieldNote('time', scope.problem(context, EditorField.time)),
      ],
    );
  }
}

class _Ending extends StatelessWidget {
  const _Ending();

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final FormScope(:form, :draft) = FormScope.of(context);
    return _WithNotes(
      const [EditorField.end],
      child: RuleLine(
        children: [
          ArcadeToggle(
            id: 'end',
            label: texts.screensEditorEndsOnDate,
            value: draft.hasEnd,
            busy: form.busy,
            onChanged: (on) => form.change((draft) => draft.copyWith(hasEnd: on)),
          ),
          if (draft.hasEnd)
            _DayField(
              EditorField.end,
              label: texts.screensEditorEndDate,
              inLine: true,
              value: draft.endDate,
              edit: (draft, day) => draft.copyWith(endDate: day),
            ),
        ],
      ),
    );
  }
}

/// A date of the schedule. With [inLine] it stands among words that say what it is, and its note is under the line.
class _DayField extends ConsumerWidget {
  const _DayField(
    this.field, {
    super.key,
    required this.label,
    required this.value,
    required this.edit,
    this.hint,
    this.inLine = false,
  });

  final EditorField field;
  final String label;
  final String value;
  final Draft Function(Draft draft, String day) edit;
  final String? hint;
  final bool inLine;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = FormScope.of(context);
    final problem = scope.problem(context, field);
    return ArcadeDateField(
      id: field.name,
      label: label,
      hideLabel: inLine,
      hint: hint,
      words: dateWords(context, ref.watch(formatProvider)),
      today: scope.today,
      busy: scope.busy,
      focusNode: scope.node(field),
      error: inLine ? null : problem,
      invalidBecause: inLine ? problem : null,
      value: value.isEmpty ? null : value,
      onChanged: (day) => scope.form.change((draft) => edit(draft, day ?? '')),
      onSubmitted: () => scope.sendFrom(field),
    );
  }
}

/// A number among the words of a rule.
class _CountField extends StatelessWidget {
  const _CountField(
    this.field, {
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.edit,
  });

  final EditorField field;
  final String label;
  final String value;
  final int min;
  final int max;
  final Draft Function(Draft draft, String number) edit;

  @override
  Widget build(BuildContext context) {
    final scope = FormScope.of(context);
    return ArcadeNumberField(
      id: field.name,
      label: label,
      hideLabel: true,
      min: min,
      max: max,
      busy: scope.busy,
      focusNode: scope.node(field),
      invalidBecause: scope.problem(context, field),
      value: value,
      onChanged: (number) => scope.form.change((draft) => edit(draft, number)),
      onSubmitted: () => scope.sendFrom(field),
    );
  }
}

class _UnitSelect extends StatelessWidget {
  const _UnitSelect({required this.value, required this.count, required this.edit});

  final IntervalUnit value;
  final int count;
  final Draft Function(Draft draft, IntervalUnit unit) edit;

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final form = FormScope.of(context).form;
    return ArcadeSelect(
      id: 'unit',
      label: texts.screensEditorUnitLabel,
      busy: form.busy,
      value: value.toJson(),
      options: [
        SelectOption(IntervalUnit.days.toJson(), texts.screensEditorUnitDays(count: count)),
        SelectOption(IntervalUnit.weeks.toJson(), texts.screensEditorUnitWeeks(count: count)),
        SelectOption(IntervalUnit.months.toJson(), texts.screensEditorUnitMonths(count: count)),
        SelectOption(IntervalUnit.years.toJson(), texts.screensEditorUnitYears(count: count)),
      ],
      onChanged: (unit) => form.change((draft) => edit(draft, IntervalUnit.fromJson(unit))),
    );
  }
}

/// A line of the schedule with the notes of its fields under it.
class _WithNotes extends StatelessWidget {
  const _WithNotes(this.fields, {required this.child});

  final List<EditorField> fields;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [child, for (final field in fields) FieldNote(field.name, FormScope.of(context).problem(context, field))],
  );
}

Widget _word(BuildContext context, String word) => ArcadeText(word, style: context.type.bodyStrong);

/// The number that the words around a field agree with. A field without a number reads as many.
int _countOf(String every) => isEvery(every) ? int.parse(every) : 2;
