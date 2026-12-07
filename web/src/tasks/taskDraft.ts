import type { components } from "../api/gen/schema";
import type { Task, TaskInput } from "./queries";

type Schedule = components["schemas"]["TaskSchedule"];
export type IntervalUnit = components["schemas"]["IntervalUnit"];

export type DateMode = "scheduledDay" | "deadline" | "noDate";
/** The kinds of schedule the editor offers. */
export type Kind = "oneOff" | "afterCompletion";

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

/**
 * A new task starts as: nothing typed, one-off, on a day, today (the household's), nobody, no room. Should it be made
 * to repeat, it starts at every 1 month, first due today, with no end.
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
  };
  const schedule = task.schedule;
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
  // The editor does not offer the calendar kind yet: such a task opens as a new draft.
  if (schedule.kind === "calendar") return base;
  const when = schedule.when;
  return { ...base, mode: when.mode, date: when.mode === "noDate" ? today : when.date };
}

/** The part of a schedule that is missing or unusable, for the note that says so; null when the schedule can be sent. */
export type ScheduleProblem = "date" | "every" | "firstDue" | "end";

export function problemOf(draft: Draft): ScheduleProblem | null {
  if (draft.kind === "oneOff") return draft.mode !== "noDate" && !isDay(draft.date) ? "date" : null;
  if (!isEvery(draft.every)) return "every";
  if (!isDay(draft.firstDue)) return "firstDue";
  if (draft.hasEnd && !isDay(draft.endDate)) return "end";
  return null;
}

/** The schedule the draft describes, or null while something it needs is missing (see `problemOf`). */
export function scheduleOf(draft: Draft): Schedule | null {
  if (problemOf(draft)) return null;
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
 * Which field of a repeating schedule the server's refusal (a date in the past, an end before the first due date) is
 * about. The refusal carries words and no field, so it is told from the dates: an end date that is before the first
 * due date or before today is the end's; anything else is the first due date's.
 */
export function refusedFieldOf(draft: Draft, today: string): "date" | "firstDue" | "end" {
  if (draft.kind === "oneOff") return "date";
  return draft.hasEnd && isDay(draft.endDate) && (draft.endDate < draft.firstDue || draft.endDate < today) ? "end" : "firstDue";
}

/** The day a saved schedule first shows on Now when it is later than today, else null. */
export function laterDayOf(schedule: Schedule, today: string): string | null {
  if (schedule.kind === "afterCompletion") return schedule.firstDue > today ? schedule.firstDue : null;
  // A calendar rule's first date is the server's to compute; the editor does not save one yet.
  if (schedule.kind === "calendar") return null;
  return schedule.when.mode === "scheduledDay" && schedule.when.date > today ? schedule.when.date : null;
}

/** The body of the request: every field, since a PUT empties what it leaves out. Nothing is cut or cleaned here. */
export function inputOf(draft: Draft): TaskInput | null {
  const schedule = scheduleOf(draft);
  if (!schedule) return null;
  return {
    title: draft.title,
    ...(draft.notes.trim() === "" ? {} : { notes: draft.notes }),
    schedule,
    ...(draft.assigneeId ? { assignee_id: draft.assigneeId } : {}),
    ...(draft.roomId ? { room_id: draft.roomId } : {}),
  };
}
