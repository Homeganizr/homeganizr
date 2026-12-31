import { expect, type APIRequestContext, type APIResponse } from "@playwright/test";
import { authenticator } from "./codes";
import { linkFromMail, uniqueEmail } from "./mail";
import { setupCode } from "./server";

/** The server's API, to prepare what a test starts from. The session cookie stays in the context of the request. */

export type Member = { id: string; name: string; email: string; password: string };

export const password = "correct horse battery";

async function answer<T>(response: APIResponse, status = 200): Promise<T> {
  // The address only: what was sent can hold a password.
  expect(response.status(), new URL(response.url()).pathname).toBe(status);
  return (status === 204 || status === 202 ? undefined : await response.json()) as T;
}

/**
 * Now is between 3:00 and 18:00 in the time zone of the household, so that no test runs over its midnight. All tests
 * count days from the household's own day.
 */
export const timeZone = [
  "Europe/Paris",
  "America/New_York",
  "America/Los_Angeles",
  "Pacific/Auckland",
  "Asia/Tokyo",
  "Asia/Kolkata",
].find((zone) => {
  const hour = Number(new Intl.DateTimeFormat("en-GB", { timeZone: zone, hour: "2-digit", hourCycle: "h23" }).format());
  return hour >= 3 && hour < 18;
})!;

/** Today in the household, as "2026-12-31", plus some days. */
export function day(plus = 0): string {
  const today = new Intl.DateTimeFormat("en-CA", { timeZone }).format();
  const date = new Date(`${today}T00:00:00Z`);
  date.setUTCDate(date.getUTCDate() + plus);
  return date.toISOString().slice(0, 10);
}

/** The first run of the server. The owner of its household is then signed in. */
export async function setUpHousehold(request: APIRequestContext): Promise<Member> {
  const owner = { name: "Sam", email: uniqueEmail(), password };
  const me = await answer<{ member: { id: string } }>(
    await request.post("/api/v1/setup", {
      data: { code: setupCode, ...owner, time_zone: timeZone, language: "en" },
    }),
    201,
  );
  return { id: me.member.id, ...owner };
}

/** Adds a member to the household of `owner`. The new member is then signed in at `request`. */
export async function joinHousehold(owner: APIRequestContext, request: APIRequestContext, name: string) {
  const email = uniqueEmail();
  await answer(await owner.post("/api/v1/invites", { data: { name, email, password } }), 201);
  const { secret } = await linkFromMail(email, "/join");
  await answer(await request.post("/api/v1/invite-acceptances", { data: { token: secret, password } }), 201);
  return { name, email, password };
}

type Made = { id: string };

/** Adds a place, by default directly in the home. */
export async function addPlace(request: APIRequestContext, name: string, parentId?: string): Promise<string> {
  const parent = parentId ?? (await home(request));
  return (await answer<Made>(await request.post("/api/v1/places", { data: { name, parent_id: parent } }), 201)).id;
}

type Place = { id: string; name: string; parent_id?: string };

export async function places(request: APIRequestContext): Promise<Place[]> {
  return answer<Place[]>(await request.get("/api/v1/places"));
}

const home = async (request: APIRequestContext) => (await places(request)).find(({ parent_id }) => !parent_id)!.id;

type NewItem = { quantity?: number; minimum?: number; expires_on?: string };

export async function addItem(request: APIRequestContext, placeId: string, name: string, more: NewItem = {}) {
  const data = { name, place_id: placeId, ...more };
  return (await answer<Made>(await request.post("/api/v1/items", { data }), 201)).id;
}

/** Deletes a place. What is in it moves one level up. */
export async function removePlace(request: APIRequestContext, id: string) {
  await answer(await request.delete(`/api/v1/places/${id}`), 204);
}

type NewTask = { everyDays?: number; placeIds?: string[]; steps?: string[] };

/** Adds a task for today. With `everyDays` it repeats that many days after it is done. */
export async function addTask(request: APIRequestContext, title: string, { everyDays, placeIds, steps }: NewTask = {}) {
  const schedule = everyDays
    ? { kind: "afterCompletion", every: everyDays, unit: "days", firstDue: day() }
    : { kind: "oneOff", when: { mode: "scheduledDay", date: day() } };
  const data = { title, schedule, place_ids: placeIds, steps: steps?.map((text) => ({ text })) };
  return (await answer<Made>(await request.post("/api/v1/tasks", { data }), 201)).id;
}

type Entry = { occurrence_id: string; title: string };
type Now = { due_today: Entry[]; still_open: Entry[]; any_time: Entry[] };

/** The occurrence of a task on Now, which its row there has in its names. Undefined when it is not there. */
export async function occurrenceOf(request: APIRequestContext, title: string): Promise<string | undefined> {
  const now = await answer<Now>(await request.get("/api/v1/now"));
  return [...now.due_today, ...now.still_open, ...now.any_time].find((entry) => entry.title === title)?.occurrence_id;
}

/** Turns two-step sign-in on for who is signed in at `request`. Gives their authenticator app and their recovery codes. */
export async function turnOnTwoStep(request: APIRequestContext, password: string) {
  const setup = await request.post("/api/v1/me/two-step/setup", { data: { password } });
  const app = authenticator((await answer<{ secret: string }>(setup)).secret);
  const confirmed = await request.post("/api/v1/me/two-step", { data: { code: await app() } });
  return { app, recovery: (await answer<{ recovery_codes: string[] }>(confirmed)).recovery_codes };
}
