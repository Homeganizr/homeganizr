import 'package:flutter/foundation.dart' show listEquals, setEquals;
import 'package:freezed_annotation/freezed_annotation.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../schedule_words.dart';

part 'task_draft.freezed.dart';

/// The most steps that a task can have.
const taskStepsLimit = 20;

/// The longest step, in characters.
const taskStepLength = 120;

/// A step as it is in the form. [key] names it there; a step that the task has also has its [id].
typedef DraftStep = ({String key, String? id, String text});

/// The kinds of schedule that the editor offers.
enum Kind { oneOff, afterCompletion, calendar }

enum DateMode { scheduledDay, deadline, noDate }

/// What a task that repeats after completion is counted from, when it is new.
enum AfterStart { firstDue, lastDone }

enum Pattern { interval, weekdays, dayOfMonth, nthWeekday }

/// What "every N" may be, as the contract says.
const everyMin = 1;
const everyMax = 999;
const dayMin = 1;
const dayMax = 31;

bool isDay(String value) => RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value);
bool isEvery(String value) => _isWhole(value, everyMin, everyMax);
bool isDayOfMonth(String value) => _isWhole(value, dayMin, dayMax);

bool _isWhole(String value, int min, int max) {
  if (!RegExp(r'^\d{1,3}$').hasMatch(value) || value.length > '$max'.length) return false;
  final number = int.parse(value);
  return number >= min && number <= max;
}

/// What a task of this kind does when its day passes, until the member says otherwise.
MissPolicy defaultPolicyOf(Kind kind) => kind == Kind.calendar ? MissPolicy.autoDiscard : MissPolicy.staysUntilHandled;

/// The part of a schedule that is missing or cannot be used.
enum ScheduleProblem { date, every, firstDue, lastDone, end, weekdays, day, from }

/// What the server's refusal of a schedule is about.
enum RefusedPart { date, firstDue, lastDone, end, rule }

/// What the form of the editor holds while it is open: texts, as typed. It belongs to the form until it is saved. The
/// fields of a kind that is not chosen are kept, so that choosing it again finds what was typed there.
@freezed
abstract class Draft with _$Draft {
  const factory Draft({
    @Default('') String title,
    @Default('') String notes,
    @Default(Kind.oneOff) Kind kind,
    @Default(DateMode.scheduledDay) DateMode mode,

    /// One-off: "2026-12-12". Kept while "No date" is chosen.
    required String date,
    @Default(false) bool hasTime,

    /// "20:30", or empty.
    @Default('') String timeOfDay,

    /// Repeats after completion: the N of "every N".
    @Default('1') String every,
    @Default(IntervalUnit.months) IntervalUnit unit,
    required String firstDue,
    @Default(AfterStart.firstDue) AfterStart afterStart,
    @Default('') String lastDone,

    /// "Ends on a date", for both kinds that repeat.
    @Default(false) bool hasEnd,

    /// Kept while the switch is off.
    @Default('') String endDate,

    /// Repeats on the calendar.
    @Default(Pattern.interval) Pattern pattern,

    /// The N of every pattern: weeks for the weekdays, months for the last two.
    @Default('1') String calEvery,
    @Default(IntervalUnit.weeks) IntervalUnit calUnit,
    @Default(<Weekday>{}) Set<Weekday> chosenDays,
    @Default('1') String day,
    @Default(NthWeekdayRuleOrdinal.first) NthWeekdayRuleOrdinal ordinal,
    @Default(Weekday.monday) Weekday weekday,

    /// The date that the rule is counted from. It may be in the past.
    required String calFrom,

    /// The schedule of a task that this build does not know. It is not shown, and goes back to the server as it came.
    Schedule? kept,

    /// Used only while it is shown: see [hasDay].
    @Default(MissPolicy.staysUntilHandled) MissPolicy missPolicy,

    /// The member has chosen it. Until then it follows the kind.
    @Default(false) bool policyTouched,

    /// A member's id, or empty for nobody.
    @Default('') String assigneeId,

    /// The ids of the places that the task is at (never Home), in the order that the member chose.
    @Default(<String>[]) List<String> placeIds,

    /// The steps, in the order that the member chose.
    @Default(<DraftStep>[]) List<DraftStep> steps,

    /// The ids of the items that the task needs. Their order says nothing.
    @Default(<String>[]) List<String> itemIds,
  }) = _Draft;

  const Draft._();

  /// A new task: one-off, on [today], the household's day.
  factory Draft.blank(String today) => Draft(date: today, firstDue: today, calFrom: today);

  /// A task as it is. The fields of the other kinds start as for a new task.
  factory Draft.of(TaskDetail task, String today) {
    final base = Draft.blank(today).copyWith(
      title: task.title,
      notes: task.notes ?? '',
      hasTime: task.timeOfDay != null,
      timeOfDay: task.timeOfDay?.value ?? '',
      assigneeId: task.assigneeId ?? '',
      placeIds: [for (final place in task.places) place.id],
      steps: [for (final step in task.steps) (key: step.id, id: step.id, text: step.text)],
      itemIds: [for (final item in task.items) item.id],
      // Another kind does not change, without a word, the policy that the task has.
      missPolicy: task.missPolicy,
      policyTouched: true,
    );
    if (!_isKnown(task.schedule)) return base.copyWith(kept: ScheduleUnknown(task.schedule.toJson()));
    switch (task.schedule) {
      case OneOffSchedule(:final when2):
        return switch (when2) {
          OneOffOnDay(:final date) => base.copyWith(date: date),
          OneOffByDeadline(:final date) => base.copyWith(mode: DateMode.deadline, date: date),
          _ => base.copyWith(mode: DateMode.noDate),
        };
      case AfterCompletionSchedule(:final every, :final unit, :final firstDue, :final end):
        return base.copyWith(
          kind: Kind.afterCompletion,
          every: '${every.value}',
          unit: unit,
          firstDue: firstDue,
          hasEnd: end != null,
          endDate: end ?? '',
        );
      case CalendarSchedule(:final from, :final end, :final rule):
        final calendar = base.copyWith(kind: Kind.calendar, calFrom: from, hasEnd: end != null, endDate: end ?? '');
        return switch (rule) {
          IntervalRule(:final every, :final unit) => calendar.copyWith(calEvery: '${every.value}', calUnit: unit),
          WeekdaysRule(:final every, :final weekdays) => calendar.copyWith(
            pattern: Pattern.weekdays,
            calEvery: '${every.value}',
            chosenDays: weekdays.toSet(),
          ),
          DayOfMonthRule(:final every, :final day) => calendar.copyWith(
            pattern: Pattern.dayOfMonth,
            calEvery: '${every.value}',
            day: '$day',
          ),
          NthWeekdayRule(:final every, :final ordinal, :final weekday) => calendar.copyWith(
            pattern: Pattern.nthWeekday,
            calEvery: '${every.value}',
            ordinal: ordinal,
            weekday: weekday,
          ),
          CalendarRuleUnknown() => calendar,
        };
      case TaskScheduleUnknown():
        return base;
    }
  }

  /// This draft after a change of [before]: what follows from another field is put right.
  Draft after(Draft before) {
    var next = this;
    if (!hasDay) next = next.copyWith(hasTime: false, timeOfDay: '');
    if (missPolicy != before.missPolicy) return next.copyWith(policyTouched: true);
    if (kind != before.kind && !policyTouched) return next.copyWith(missPolicy: defaultPolicyOf(kind));
    return next;
  }

  /// What the form holds after the task changed elsewhere, from [base] to [theirs]: a field that the member changed
  /// keeps what they typed, and every other field follows the task.
  ///
  /// An untouched choice (the kind, the date mode, the pattern or a switch) is kept only when the one of [theirs] would
  /// hide what the member typed, or count it in another unit.
  Draft merged({required Draft base, required Draft theirs}) {
    bool mine(Object? Function(Draft draft) field) => field(this) != field(base);
    T pick<T>(T Function(Draft draft) field, {bool keep = false}) => field(keep || mine(field) ? this : theirs);

    final daysChanged = !setEquals(chosenDays, base.chosenDays);
    final newKind = mine((d) => d.kind);
    final newMode = mine((d) => d.mode);
    final newPattern = mine((d) => d.pattern);
    final typedDate = mine((d) => d.date);
    final typedTime = hasTime && (mine((d) => d.hasTime) || mine((d) => d.timeOfDay));
    final typedEnd = hasEnd && (mine((d) => d.hasEnd) || mine((d) => d.endDate));
    final theirsOnce = theirs.kind == Kind.oneOff;
    final theirsUndated = theirsOnce && theirs.mode == DateMode.noDate;

    final keepsKind =
        (typedTime && !theirs.hasDay) ||
        (typedEnd && theirsOnce) ||
        switch (kind) {
          Kind.oneOff => newMode || typedDate,
          Kind.afterCompletion =>
            mine((d) => d.every) || mine((d) => d.unit) || mine((d) => d.firstDue) || usesLastDone,
          Kind.calendar =>
            newPattern ||
                daysChanged ||
                mine((d) => d.calEvery) ||
                mine((d) => d.calUnit) ||
                mine((d) => d.day) ||
                mine((d) => d.ordinal) ||
                mine((d) => d.weekday) ||
                mine((d) => d.calFrom),
        };
    final shownKind = newKind || keepsKind ? kind : theirs.kind;
    // [theirs] is about another kind: what it holds for this one is not what the task has.
    final ours = shownKind != theirs.kind;
    final once = ours && shownKind == Kind.oneOff;
    final after = ours && shownKind == Kind.afterCompletion;
    final calendar = ours && shownKind == Kind.calendar;

    // What "every N" counts under the pattern of a draft.
    IntervalUnit counted(Draft draft) => switch (draft.pattern) {
      Pattern.interval => draft.calUnit,
      Pattern.weekdays => IntervalUnit.weeks,
      Pattern.dayOfMonth || Pattern.nthWeekday => IntervalUnit.months,
    };
    bool hidden(bool typed, Set<Pattern> shownBy) => typed && !shownBy.contains(theirs.pattern);
    final keepsPattern =
        newPattern ||
        hidden(mine((d) => d.calUnit), {Pattern.interval}) ||
        hidden(daysChanged, {Pattern.weekdays}) ||
        hidden(mine((d) => d.day), {Pattern.dayOfMonth}) ||
        hidden(mine((d) => d.ordinal) || mine((d) => d.weekday), {Pattern.nthWeekday}) ||
        (mine((d) => d.calEvery) && theirs.pattern != pattern && counted(theirs) != counted(this));
    // [theirs] is about another pattern: the same holds for the fields of this one.
    final rule = calendar || (keepsPattern && theirs.pattern != pattern);
    final otherCount = calendar || (rule && counted(theirs) != counted(this));

    return theirs.copyWith(
      title: pick((d) => d.title),
      notes: pick((d) => d.notes),
      kind: shownKind,
      // A task with no date has neither a mode that shows one nor a date of its own.
      mode: pick((d) => d.mode, keep: once || (theirsUndated && (typedDate || typedTime))),
      date: pick((d) => d.date, keep: once || (theirsUndated && (newMode || typedDate || typedTime))),
      hasTime: pick((d) => d.hasTime, keep: mine((d) => d.timeOfDay)),
      timeOfDay: pick((d) => d.timeOfDay),
      every: pick((d) => d.every, keep: after),
      unit: pick((d) => d.unit, keep: after),
      firstDue: pick((d) => d.firstDue, keep: after),
      afterStart: pick((d) => d.afterStart),
      lastDone: pick((d) => d.lastDone),
      // A one-off task has no end of its own.
      hasEnd: pick((d) => d.hasEnd, keep: (theirsOnce && (after || calendar)) || mine((d) => d.endDate)),
      endDate: pick((d) => d.endDate, keep: theirsOnce && (after || calendar)),
      pattern: pick((d) => d.pattern, keep: calendar || keepsPattern),
      calEvery: pick((d) => d.calEvery, keep: otherCount),
      calUnit: pick((d) => d.calUnit, keep: rule),
      chosenDays: rule || daysChanged ? chosenDays : theirs.chosenDays,
      day: pick((d) => d.day, keep: rule),
      ordinal: pick((d) => d.ordinal, keep: rule),
      weekday: pick((d) => d.weekday, keep: rule),
      calFrom: pick((d) => d.calFrom, keep: calendar),
      missPolicy: pick((d) => d.missPolicy),
      policyTouched: pick((d) => d.policyTouched),
      assigneeId: pick((d) => d.assigneeId),
      placeIds: hasPlacesOf(base) ? theirs.placeIds : placeIds,
      steps: hasStepsOf(base) ? theirs.steps : steps,
      itemIds: hasItemsOf(base) ? theirs.itemIds : itemIds,
    );
  }

  /// Whether both name the same places, in the same order.
  bool hasPlacesOf(Draft other) => listEquals(placeIds, other.placeIds);

  /// Whether both have the same steps with the same words, in the same order.
  bool hasStepsOf(Draft other) => listEquals(steps, other.steps);

  /// Whether both name the same items, in any order.
  bool hasItemsOf(Draft other) => setEquals(itemIds.toSet(), other.itemIds.toSet());

  /// A one-off task with no date has neither a time nor a miss policy.
  bool get hasDay => kept != null || kind != Kind.oneOff || mode != DateMode.noDate;

  bool get usesLastDone => kind == Kind.afterCompletion && afterStart == AfterStart.lastDone;

  /// "Last done" is today or later. It is said as soon as the day is picked.
  bool isLastDoneLate(String today) => usesLastDone && isDay(lastDone) && lastDone.compareTo(today) >= 0;

  bool get missesTime => hasDay && hasTime && timeOfDay.isEmpty;

  String? get time => hasDay && hasTime && timeOfDay.isNotEmpty ? timeOfDay : null;

  /// What the task is saved with: the chosen policy while it is shown.
  MissPolicy get policy => hasDay ? missPolicy : MissPolicy.staysUntilHandled;

  /// The first thing that the schedule needs, in the order in which the form reads. Null when it can be sent.
  ScheduleProblem? problem(String today) {
    if (kept != null) return null;
    final end = hasEnd && !isDay(endDate) ? ScheduleProblem.end : null;
    switch (kind) {
      case Kind.oneOff:
        return mode != DateMode.noDate && !isDay(date) ? ScheduleProblem.date : null;
      case Kind.afterCompletion:
        if (!isEvery(every)) return ScheduleProblem.every;
        if (usesLastDone) {
          if (!isDay(lastDone) || isLastDoneLate(today)) return ScheduleProblem.lastDone;
        } else if (!isDay(firstDue)) {
          return ScheduleProblem.firstDue;
        }
        return end;
      case Kind.calendar:
        if (pattern == Pattern.weekdays && chosenDays.isEmpty) return ScheduleProblem.weekdays;
        if (pattern == Pattern.dayOfMonth && !isDayOfMonth(day)) return ScheduleProblem.day;
        if (!isEvery(calEvery)) return ScheduleProblem.every;
        if (!isDay(calFrom)) return ScheduleProblem.from;
        return end;
    }
  }

  /// The schedule in the contract's words, or null while something is missing: see [problem].
  Schedule? schedule(String today) {
    if (kept != null) return kept;
    if (problem(today) != null) return null;
    final end = hasEnd ? endDate : null;
    switch (kind) {
      case Kind.oneOff:
        return OneOffSchedule(
          when2: switch (mode) {
            DateMode.scheduledDay => OneOffOnDay(date: date),
            DateMode.deadline => OneOffByDeadline(date: date),
            DateMode.noDate => const OneOffNoDate(),
          },
        );
      case Kind.afterCompletion:
        return AfterCompletionInput(
          every: Every(int.parse(every)),
          unit: unit,
          firstDue: usesLastDone ? null : firstDue,
          lastDone: usesLastDone ? lastDone : null,
          end: end,
        );
      case Kind.calendar:
        final every = Every(int.parse(calEvery));
        return CalendarSchedule(
          from: calFrom,
          end: end,
          rule: switch (pattern) {
            Pattern.interval => IntervalRule(every: every, unit: calUnit),
            Pattern.weekdays => WeekdaysRule(
              every: every,
              weekdays: [
                for (final day in weekdays)
                  if (chosenDays.contains(day)) day,
              ],
            ),
            Pattern.dayOfMonth => DayOfMonthRule(every: every, day: int.parse(day)),
            Pattern.nthWeekday => NthWeekdayRule(every: every, ordinal: ordinal, weekday: weekday),
          },
        );
    }
  }

  /// The body of the request, or null while the schedule is not complete. Nothing is cut or cleaned here.
  ///
  /// [placesChosen], [stepsChosen] and [itemsChosen] say whether the member changed the places, the steps and the items.
  /// Only then they are sent,
  /// all of them, and an empty list takes them all away. Otherwise the server keeps those that the task has.
  TaskInput? input(String today, {bool placesChosen = false, bool stepsChosen = false, bool itemsChosen = false}) {
    final schedule = this.schedule(today);
    if (schedule == null) return null;
    return TaskInput(
      title: TaskTitle(title),
      notes: _blankNotes.hasMatch(notes) ? null : TaskNotes(notes),
      schedule: schedule,
      timeOfDay: switch (time) {
        final time? => TimeOfDay(time),
        null => null,
      },
      missPolicy: policy,
      assigneeId: assigneeId.isEmpty ? null : assigneeId,
      placeIds: placesChosen ? placeIds : null,
      steps: stepsChosen ? [for (final step in steps) TaskStepInput(id: step.id, text: TaskStepText(step.text))] : null,
      itemIds: itemsChosen ? itemIds : null,
    );
  }

  /// Which part of the form the server's refusal of the schedule is about, or null when the form shows none. [field] is
  /// the path in the refusal; an answer without one is placed by the dates in the form.
  RefusedPart? refusedPart(String today, String? field) {
    if (kept != null) return null;
    switch (kind) {
      case Kind.oneOff:
        return RefusedPart.date;
      case Kind.calendar:
        return hasEnd ? RefusedPart.end : RefusedPart.rule;
      case Kind.afterCompletion:
        if (hasEnd && field == 'afterCompletion.end') return RefusedPart.end;
        if (usesLastDone) return RefusedPart.lastDone;
        if (field == 'afterCompletion.firstDue' || field == 'afterCompletion.lastDone') return RefusedPart.firstDue;
        final endTooEarly = endDate.compareTo(firstDue) < 0 || endDate.compareTo(today) < 0;
        return hasEnd && isDay(endDate) && endTooEarly ? RefusedPart.end : RefusedPart.firstDue;
    }
  }
}

/// Whether the form can show all of [schedule]. A newer server can have a kind, a rule or a word that this build lacks.
bool _isKnown(TaskSchedule schedule) => switch (schedule) {
  OneOffSchedule(when2: OneOffWhenUnknown()) => false,
  AfterCompletionSchedule(unit: IntervalUnitUnknown()) => false,
  CalendarSchedule(:final rule) => switch (rule) {
    IntervalRule(unit: IntervalUnitUnknown()) => false,
    WeekdaysRule(weekdays: final chosen) => chosen.every(weekdays.contains),
    NthWeekdayRule(ordinal: NthWeekdayRuleOrdinalUnknown()) || NthWeekdayRule(weekday: WeekdayUnknown()) => false,
    CalendarRuleUnknown() => false,
    _ => true,
  },
  TaskScheduleUnknown() => false,
  _ => true,
};

/// Notes that hold nothing: only spaces and line breaks. A tab or another control character is not blank here: the server
/// refuses such notes, so they must be sent.
final _blankNotes = RegExp(r'^[\p{Zs}\n\r]*$', unicode: true);
