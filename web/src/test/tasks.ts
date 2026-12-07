import type { components } from "../api/gen/schema";

type Schemas = components["schemas"];
export type NowEntry = Schemas["NowEntry"];
export type Now = Schemas["Now"];
export type Task = Schemas["Task"];

/** Fixed ids: the same shape as the server's. */
export const id = (kind: string, n: number) => `0198${kind}000-0000-7000-8000-${String(n).padStart(12, "0")}`;

export const alex: Schemas["HouseholdMember"] = { id: id("a", 2), name: "Alex", colour: "lime" };
export const samMember: Schemas["HouseholdMember"] = { id: id("a", 1), name: "Sam", colour: "yellow" };
export const kitchen: Schemas["Room"] = { id: id("b", 1), name: "Kitchen" };
export const garage: Schemas["Room"] = { id: id("b", 2), name: "Garage" };

/** An entry of Now, with a title of its own and no date unless given. */
export function entry(n: number, title: string, over: Partial<NowEntry> = {}): NowEntry {
  return { occurrence_id: id("c", n), task_id: id("d", n), title, schedule: { kind: "oneOff", when: { mode: "noDate" } }, ...over };
}

export const emptyNow = (today = "2026-12-02"): Now => ({ today, due_today: [], still_open: [], any_time: [] });

export function task(n: number, title: string, over: Partial<Task> = {}): Task {
  return { id: id("d", n), title, schedule: { kind: "oneOff", when: { mode: "noDate" } }, miss_policy: "staysUntilHandled", ...over };
}

export type Upcoming = Schemas["Upcoming"];
export type UpcomingEntry = Schemas["UpcomingEntry"];

/** The task's open occurrence on Upcoming: it can be completed or discarded early. */
export function upcomingEntry(n: number, title: string, over: Partial<UpcomingEntry> = {}): UpcomingEntry {
  return { occurrence_id: id("c", n), actionable: true, deadline: false, task_id: id("d", n), title, schedule: { kind: "oneOff", when: { mode: "noDate" } }, ...over };
}
/** A later date of a calendar task: it has no occurrence and cannot be acted on. */
export function projection(n: number, title: string, over: Partial<UpcomingEntry> = {}): UpcomingEntry {
  return { actionable: false, deadline: false, task_id: id("d", n), title, schedule: { kind: "oneOff", when: { mode: "noDate" } }, ...over };
}
/** The window that starts the day after `today` and ends 35 days after it. */
export const upcoming = (days: Upcoming["days"], today = "2026-12-02", from = "2026-12-03", to = "2027-01-06"): Upcoming => ({ today, from, to, days });
