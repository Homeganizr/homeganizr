import type { components } from "../api/gen/schema";
import type { Task, TaskInput } from "./queries";

type Schedule = components["schemas"]["TaskSchedule"];
export type IntervalUnit = components["schemas"]["IntervalUnit"];
export type MissPolicy = components["schemas"]["MissPolicy"];
export type Weekday = components["schemas"]["Weekday"];
type CalendarRule = components["schemas"]["CalendarRule"];
export type Pattern = CalendarRule["pattern"];
export type Ordinal = Extract<CalendarRule, { pattern: "nthWeekday" }>["ordinal"];

/** The week as the contract lists it and the editor shows it: Monday first. */
export const weekdays: readonly Weekday[] = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"];
export const ordinals: readonly Ordinal[] = ["first", "second", "third", "fourth", "last"];
export const patterns: readonly Pattern[] = ["interval", "weekdays", "dayOfMonth", "nthWeekday"];

export type DateMode = "scheduledDay" | "deadline" | "noDate";
/** The kinds of schedule the editor offers. */
export type Kind = "oneOff" | "afterCompletion" | "calendar";

/**
 * What the editor's form holds while it is open: strings, as typed. Local to the form until saved. The fields of the
 * kind that is not chosen are kept, so that choosing it again finds what was typed there.
 */
export type Draft = {
  title: string;
  notes: string;
  kind: Kind;
  mode: DateMode;
  /** One-off: "2026-12-12". Kept while "No date" is chosen, so that choosing a day again finds it. */
  date: string;
  /** Repeats after completion: the N of "every N", as typed ("" while empty). */
  every: string;
  unit: IntervalUnit;
  /** The first due date. */
  firstDue: string;
  /** The "Ends on a date" switch. */
  hasEnd: boolean;
  /** The end date, kept while the switch is off. */
  endDate: string;
  /** Repeats on the calendar: which pattern, and its fields (each kept while another pattern is chosen). */
  pattern: Pattern;
  /** The N of "every N", as typed, for every pattern ("" while empty). Days, weeks, months or years for the interval pattern; weeks for weekdays; months for the others. */
  calEvery: string;
  calUnit: IntervalUnit;
  weekdays: Weekday[];
  /** The day of the month, as typed. */
  day: string;
  ordinal: Ordinal;
  weekday: Weekday;
  /** The date the rule is counted from; it may be in the past. */
  calFrom: string;
  /** What happens when the day passes. Used only while it is shown (see `policyShown`). */
  missPolicy: MissPolicy;
  /** Whether the member has chosen it: until then it follows the default of the kind. */
  policyTouched: boolean;
  /** A member's id, or "" for nobody. */
  assigneeId: string;
  /** A room's id, or "" for no room. */
  roomId: string;
};

export const isDay = (value: string) => /^\d{4}-\d{2}-\d{2}$/.test(value);

/** What "every N" may be: a whole number from 1 to 999, as the contract says. */
export const everyMin = 1;
export const everyMax = 999;
export const isEvery = (value: string) => /^\d{1,3}$/.test(value) && Number(value) >= everyMin && Number(value) <= everyMax;

/** What a task of this kind does when its day passes, until the member says otherwise. */
export const defaultPolicyOf = (kind: Kind): MissPolicy => (kind === "calendar" ? "auto_discard" : "stays_until_handled");

/** Whether a day of the month is a whole number from 1 to 31. */
export const isDayOfMonth = (value: string) => /^\d{1,2}$/.test(value) && Number(value) >= 1 && Number(value) <= 31;

/**
 * A new task starts as: nothing typed, one-off, on a day, today (the household's), nobody, no room. Should it be made
 * to repeat after completion, it starts at every 1 month, first due today, with no end; on the calendar, at every 1
 * week counted from today.
 */
export const newDraft = (today: string): Draft => ({
  title: "",
  notes: "",
  kind: "oneOff",
  mode: "scheduledDay",
  date: today,
  every: "1",
  unit: "months",
  firstDue: today,
  hasEnd: false,
  endDate: "",
  pattern: "interval",
  calEvery: "1",
  calUnit: "weeks",
  weekdays: [],
  day: "1",
  ordinal: "first",
  weekday: "monday",
  calFrom: today,
  missPolicy: defaultPolicyOf("oneOff"),
  policyTouched: false,
  assigneeId: "",
  roomId: "",
});

/** A task opens as itself: its schedule fills the fields of its kind, the other kind's fields start as for a new task. */
export function draftOf(task: Task, today: string): Draft {
  const base = {
    ...newDraft(today),
    title: task.title,
    notes: task.notes ?? "",
    assigneeId: task.assignee_id ?? "",
    roomId: task.room_id ?? "",
    // A task shows the policy it has, and changing its kind does not silently change it.
    missPolicy: task.miss_policy,
    policyTouched: true,
  };
  const schedule = task.schedule;
  if (schedule.kind === "calendar") {
    const { rule } = schedule;
    return {
      ...base,
      kind: "calendar",
      calFrom: schedule.from,
      hasEnd: schedule.end !== undefined,
      endDate: schedule.end ?? "",
      pattern: rule.pattern,
      calEvery: String(rule.every),
      ...(rule.pattern === "interval" ? { calUnit: rule.unit } : {}),
      ...(rule.pattern === "weekdays" ? { weekdays: weekdays.filter((day) => rule.weekdays.includes(day)) } : {}),
      ...(rule.pattern === "dayOfMonth" ? { day: String(rule.day) } : {}),
      ...(rule.pattern === "nthWeekday" ? { ordinal: rule.ordinal, weekday: rule.weekday } : {}),
    };
  }
  if (schedule.kind === "afterCompletion") {
    return {
      ...base,
      kind: "afterCompletion",
      every: String(schedule.every),
      unit: schedule.unit,
      firstDue: schedule.firstDue,
      hasEnd: schedule.end !== undefined,
      endDate: schedule.end ?? "",
    };
  }
  const when = schedule.when;
  return { ...base, mode: when.mode, date: when.mode === "noDate" ? today : when.date };
}

/** The part of a schedule that is missing or unusable, for the note that says so; null when the schedule can be sent. */
export type ScheduleProblem = "date" | "every" | "firstDue" | "end" | "weekdays" | "day" | "from";

export function problemOf(draft: Draft): ScheduleProblem | null {
  if (draft.kind === "oneOff") return draft.mode !== "noDate" && !isDay(draft.date) ? "date" : null;
  if (draft.kind === "calendar") {
    // In the order the form reads: the pattern's own fields, then how often, then the dates.
    if (draft.pattern === "weekdays" && draft.weekdays.length === 0) return "weekdays";
    if (draft.pattern === "dayOfMonth" && !isDayOfMonth(draft.day)) return "day";
    if (!isEvery(draft.calEvery)) return "every";
    if (!isDay(draft.calFrom)) return "from";
    if (draft.hasEnd && !isDay(draft.endDate)) return "end";
    return null;
  }
  if (!isEvery(draft.every)) return "every";
  if (!isDay(draft.firstDue)) return "firstDue";
  if (draft.hasEnd && !isDay(draft.endDate)) return "end";
  return null;
}

/** The schedule the draft describes, or null while something it needs is missing (see `problemOf`). */
export function scheduleOf(draft: Draft): Schedule | null {
  if (problemOf(draft)) return null;
  if (draft.kind === "calendar") {
    const every = Number(draft.calEvery);
    const rule: CalendarRule =
      draft.pattern === "interval"
        ? { pattern: "interval", every, unit: draft.calUnit }
        : draft.pattern === "weekdays"
          ? { pattern: "weekdays", every, weekdays: weekdays.filter((day) => draft.weekdays.includes(day)) }
          : draft.pattern === "dayOfMonth"
            ? { pattern: "dayOfMonth", every, day: Number(draft.day) }
            : { pattern: "nthWeekday", every, ordinal: draft.ordinal, weekday: draft.weekday };
    return { kind: "calendar", from: draft.calFrom, ...(draft.hasEnd ? { end: draft.endDate } : {}), rule };
  }
  if (draft.kind === "afterCompletion") {
    return {
      kind: "afterCompletion",
      every: Number(draft.every),
      unit: draft.unit,
      firstDue: draft.firstDue,
      ...(draft.hasEnd ? { end: draft.endDate } : {}),
    };
  }
  if (draft.mode === "noDate") return { kind: "oneOff", when: { mode: "noDate" } };
  return { kind: "oneOff", when: { mode: draft.mode, date: draft.date } };
}

/**
 * Which field of a repeating schedule the server's refusal (a date in the past, an end before the first due date, a
 * rule that never occurs) is about. The refusal carries words and no field, so it is told from the dates: an end date
 * that is before the first due date or before today is the end's; anything else is the first due date's. A calendar
 * rule is refused for its end date when it has one (before the counted-from date, or no date of the rule before it),
 * else for the rule as a whole.
 */
export function refusedFieldOf(draft: Draft, today: string): "date" | "firstDue" | "end" | "rule" {
  if (draft.kind === "oneOff") return "date";
  if (draft.kind === "calendar") return draft.hasEnd ? "end" : "rule";
  return draft.hasEnd && isDay(draft.endDate) && (draft.endDate < draft.firstDue || draft.endDate < today) ? "end" : "firstDue";
}

/** The day a saved schedule first shows on Now when it is later than today, else null. */
export function laterDayOf(schedule: Schedule, today: string): string | null {
  if (schedule.kind === "afterCompletion") return schedule.firstDue > today ? schedule.firstDue : null;
  // A calendar rule's first date is the server's to compute: the editor reads it from the preview of what was saved.
  if (schedule.kind === "calendar") return null;
  return schedule.when.mode === "scheduledDay" && schedule.when.date > today ? schedule.when.date : null;
}

/** Whether "If the day passes" is asked: not for a one-off task with no date, which has no day to pass. */
export const policyShown = (draft: Draft) => !(draft.kind === "oneOff" && draft.mode === "noDate");

/** The policy the task is saved with: the chosen one while it is shown, else the default of a task with no date. */
export const policyOf = (draft: Draft): MissPolicy => (policyShown(draft) ? draft.missPolicy : "stays_until_handled");

/**
 * The draft with a change applied. Until the member has chosen a policy, it follows the kind; once chosen (or when the
 * task already has one), it stays as it is.
 */
export function withChange(draft: Draft, patch: Partial<Draft>): Draft {
  const next = { ...draft, ...patch };
  if ("missPolicy" in patch) return { ...next, policyTouched: true };
  if ("kind" in patch && !draft.policyTouched) return { ...next, missPolicy: defaultPolicyOf(next.kind) };
  return next;
}

/** The body of the request: every field, since a PUT empties what it leaves out. Nothing is cut or cleaned here. */
export function inputOf(draft: Draft): TaskInput | null {
  const schedule = scheduleOf(draft);
  if (!schedule) return null;
  return {
    title: draft.title,
    ...(draft.notes.trim() === "" ? {} : { notes: draft.notes }),
    schedule,
    miss_policy: policyOf(draft),
    ...(draft.assigneeId ? { assignee_id: draft.assigneeId } : {}),
    ...(draft.roomId ? { room_id: draft.roomId } : {}),
  };
}
