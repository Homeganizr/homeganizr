import type { components } from "../api/gen/schema";
import type { Task, TaskInput } from "./queries";

type Schedule = components["schemas"]["OneOffSchedule"];

export type DateMode = "scheduledDay" | "deadline" | "noDate";

/** What the editor's form holds while it is open: strings, as typed. Local to the form until saved. */
export type Draft = {
  title: string;
  notes: string;
  mode: DateMode;
  /** "2026-12-12". Kept while "No date" is chosen, so that choosing a day again finds it. */
  date: string;
  /** A member's id, or "" for nobody. */
  assigneeId: string;
  /** A room's id, or "" for no room. */
  roomId: string;
};

export const isDay = (value: string) => /^\d{4}-\d{2}-\d{2}$/.test(value);

/** A new task starts as: nothing typed, on a day, today (the household's), nobody, no room. */
export const newDraft = (today: string): Draft => ({
  title: "",
  notes: "",
  mode: "scheduledDay",
  date: today,
  assigneeId: "",
  roomId: "",
});

export function draftOf(task: Task, today: string): Draft {
  // Only one-off tasks have an editor form yet; a repeating task opens as a one-off on today until the form knows its kind.
  const when = task.schedule.kind === "oneOff" ? task.schedule.when : ({ mode: "scheduledDay", date: today } as const);
  return {
    title: task.title,
    notes: task.notes ?? "",
    mode: when.mode,
    date: when.mode === "noDate" ? today : when.date,
    assigneeId: task.assignee_id ?? "",
    roomId: task.room_id ?? "",
  };
}

/** The schedule the draft describes, or null while it needs a day and has none. */
export function scheduleOf(draft: Draft): Schedule | null {
  if (draft.mode === "noDate") return { kind: "oneOff", when: { mode: "noDate" } };
  if (!isDay(draft.date)) return null;
  return { kind: "oneOff", when: { mode: draft.mode, date: draft.date } };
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
