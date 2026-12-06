import { spawnSync } from "node:child_process";
import type { APIRequestContext, Page } from "@playwright/test";
import { expect, fillSignIn, submitSignIn, type Member } from "./support";

/** Helpers for the specs about one-off tasks on Now and in the editor. */

export const phone = { width: 375, height: 812 };
export const computer = { width: 1280, height: 800 };

export type When = { mode: "scheduledDay"; date: string } | { mode: "deadline"; date: string } | { mode: "noDate" };
export type NewTask = { title: string; notes?: string; when?: When; assigneeId?: string; roomId?: string };
export type Created = { id: string; title: string };

/** The household's day, as the server says it. Specs never read the machine's clock: every date is counted from this. */
export async function householdToday(request: APIRequestContext): Promise<string> {
  const response = await request.get("/api/v1/now");
  expect(response.status()).toBe(200);
  return ((await response.json()) as { today: string }).today;
}

/** "2026-12-31" plus `days` (negative for earlier), month and year ends included. */
export function addDays(day: string, days: number): string {
  const [year, month, date] = day.split("-").map(Number);
  return new Date(Date.UTC(year, month - 1, date + days)).toISOString().slice(0, 10);
}

const local = (day: string) => {
  const [year, month, date] = day.split("-").map(Number);
  return new Date(year, month - 1, date);
};
const parts = (day: string, options: Intl.DateTimeFormatOptions) =>
  Object.fromEntries(new Intl.DateTimeFormat("en-US", options).formatToParts(local(day)).map((part) => [part.type, part.value]));

/** "Thu 31 Dec", or "Fri 1 Jan 2027" when the day is not in the year of `today` (the household's day): how the app writes a day on a task's line, in English. */
export function shortDay(day: string, today: string): string {
  const p = parts(day, { weekday: "short", day: "numeric", month: "short", year: "numeric" });
  const base = `${p.weekday} ${p.day} ${p.month}`;
  return day.slice(0, 4) === today.slice(0, 4) ? base : `${base} ${p.year}`;
}

/** "Thursday 31 December 2026": how the app writes a day in full, in English. */
export function longDay(day: string): string {
  const p = parts(day, { weekday: "long", day: "numeric", month: "long", year: "numeric" });
  return `${p.weekday} ${p.day} ${p.month} ${p.year}`;
}

export async function createTask(request: APIRequestContext, task: NewTask): Promise<Created> {
  const today = await householdToday(request);
  const response = await request.post("/api/v1/tasks", {
    data: {
      title: task.title,
      ...(task.notes ? { notes: task.notes } : {}),
      schedule: { kind: "oneOff", when: task.when ?? { mode: "scheduledDay", date: today } },
      ...(task.assigneeId ? { assignee_id: task.assigneeId } : {}),
      ...(task.roomId ? { room_id: task.roomId } : {}),
    },
  });
  expect(response.status(), await response.text()).toBe(201);
  return (await response.json()) as Created;
}

export async function createRoom(request: APIRequestContext, name: string): Promise<{ id: string; name: string }> {
  const response = await request.post("/api/v1/rooms", { data: { name } });
  expect(response.status(), await response.text()).toBe(201);
  return (await response.json()) as { id: string; name: string };
}

/**
 * Moves a task's day (and its open occurrence's) `days` earlier, in the test database, so that its day has passed.
 * The app refuses a day in the past and has no clock a test can set, so this is the one honest way to get a task into
 * "Still open": the state a task is in after its day goes by. It writes straight into the scratch database that
 * `scripts/e2e.mjs` made, through the same Compose PostgreSQL, as the admin role. Nothing in the app is involved.
 */
export function letDaysPass(taskId: string, days: number) {
  if (!/^[0-9a-f-]{36}$/.test(taskId)) throw new Error("not a task id");
  const url = process.env.HOMEGANIZR_MIGRATE_DATABASE_URL;
  if (!url) throw new Error("HOMEGANIZR_MIGRATE_DATABASE_URL is not set: run the specs through `mise run e2e`");
  const database = new URL(url).pathname.slice(1);
  if (!/^[a-z0-9_]+$/.test(database) || !database.startsWith("homeganizr_e2e")) throw new Error(`refusing to write to ${database}`);
  const sql =
    `UPDATE tasks SET one_off_date = one_off_date - ${Number(days)} WHERE id = '${taskId}';\n` +
    `UPDATE occurrences SET due = due - ${Number(days)} WHERE task_id = '${taskId}' AND state = 'open';\n`;
  const result = spawnSync("docker", ["compose", "exec", "-T", "postgres", "sh", "-c", `psql -v ON_ERROR_STOP=1 -q --username "$POSTGRES_USER" --dbname ${database}`], {
    cwd: new URL("../../", import.meta.url).pathname,
    input: sql,
    encoding: "utf8",
  });
  if (result.status !== 0) throw new Error(`could not move the task's day: ${result.stderr}`);
}

/** Signs an existing member in, in another browser context's page. */
export async function signInAs(page: Page, member: Member) {
  await page.goto("/signin");
  await fillSignIn(page, member.email, member.password);
  await submitSignIn(page).click();
  await expect(page).toHaveURL(/\/now$/);
}

/** Every request that changes something about tasks, as "METHOD /path" with ids replaced: what one press sent. */
export function writes(page: Page) {
  const calls: string[] = [];
  page.on("request", (request) => {
    const path = new URL(request.url()).pathname;
    // the plain-words preview is a read, sent while typing
    if (request.method() === "GET" || !path.startsWith("/api/v1/") || path.endsWith("/schedule/preview")) return;
    calls.push(`${request.method()} ${path.replace(/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/g, ":id")}`);
  });
  return {
    calls,
    /** Forgets what has been sent so far. */
    clear: () => void calls.splice(0),
  };
}

/** The Now screen's parts. Titles in specs are chosen so that none contains another. */
export const now = {
  section: (page: Page, name: "Today" | "Still open" | "Any time") => page.getByRole("region", { name, exact: true }),
  row: (page: Page, title: string) => page.locator("li[data-row-id]").filter({ hasText: title }),
  check: (page: Page, title: string) => page.getByRole("checkbox", { name: `Done: ${title}`, exact: true }),
  discard: (page: Page, title: string) => page.getByRole("button", { name: `Discard: ${title}`, exact: true }),
  undoDone: (page: Page, title: string) => page.getByRole("button", { name: `Undo done: ${title}`, exact: true }),
  undoDiscard: (page: Page, title: string) => page.getByRole("button", { name: `Undo discard: ${title}`, exact: true }),
  title: (page: Page, title: string) => page.getByRole("link", { name: title, exact: true }),
};

/** A row leaves after its 6 seconds and a short fold: give it room. */
export const leaves = { timeout: 12_000 };

/** The editor's fields, by their labels. */
export const editor = {
  title: (page: Page) => page.getByLabel("Title"),
  notes: (page: Page) => page.getByLabel("Notes (optional)"),
  date: (page: Page) => page.locator("input[type=date]"),
  room: (page: Page) => page.getByLabel("Room"),
  add: (page: Page) => page.getByRole("button", { name: "Add task", exact: true }),
  save: (page: Page) => page.getByRole("button", { name: "Save task", exact: true }),
  /** A choice of the keys (the date kind, the person): pressed by its label, as a finger does. */
  choose: (page: Page, name: string) => page.locator("label").filter({ has: page.getByRole("radio", { name, exact: true }) }).click(),
};

/** Opens Now and waits for its heading. */
export async function openNow(page: Page) {
  await page.goto("/now");
  await expect(page.getByRole("heading", { level: 1, name: "Now", exact: true })).toBeVisible();
  await expect(now.section(page, "Today")).toBeVisible();
}

/**
 * What the server lists on Now, by title. A spec that reloads right after a press waits for this first: the press has
 * sent its request, and a reload would cancel one still on its way, which says nothing about the app.
 */
export const listed = (request: APIRequestContext) =>
  expect.poll(async () => {
    const found = (await (await request.get("/api/v1/now")).json()) as Record<"due_today" | "still_open" | "any_time", { title: string }[]>;
    return [...found.due_today, ...found.still_open, ...found.any_time].map((entry) => entry.title).sort();
  });
