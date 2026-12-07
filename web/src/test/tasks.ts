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
  return { id: id("d", n), title, schedule: { kind: "oneOff", when: { mode: "noDate" } }, miss_policy: "stays_until_handled", ...over };
}
