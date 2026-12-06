import { QueryClient } from "@tanstack/react-query";
import { entry, emptyNow, id } from "../test/tasks";
import { applyTasksChanged, putBackInNow, refusalOf, takeFromNow, taskKeys, type Now } from "./queries";
import { ServerMessage } from "../api/serverMessage";

const one = entry(1, "One");
const two = entry(2, "Two");
const three = entry(3, "Three");
const now = (): Now => ({ ...emptyNow(), due_today: [one], still_open: [two], any_time: [three] });

function seeded() {
  const client = new QueryClient();
  client.setQueryData(taskKeys.now, now());
  return client;
}

test("the keys say what they are: a member's, and not tied to a language", () => {
  expect(taskKeys.now).toEqual(["member", "any", "now"]);
  expect(taskKeys.one(id("d", 1))).toEqual(["member", "any", "task", id("d", 1)]);
  expect(taskKeys.one("x").slice(0, taskKeys.tasks.length)).toEqual([...taskKeys.tasks]);
});

test("taking an entry out of Now remembers where it was, and putting it back restores the place", () => {
  const client = new QueryClient();
  client.setQueryData(taskKeys.now, { ...emptyNow(), any_time: [one, two, three] });
  const spot = takeFromNow(client, two.occurrence_id);
  expect(spot).toEqual({ entry: two, section: "any_time", index: 1 });
  expect(client.getQueryData<Now>(taskKeys.now)!.any_time).toEqual([one, three]);
  putBackInNow(client, spot!);
  expect(client.getQueryData<Now>(taskKeys.now)!.any_time).toEqual([one, two, three]);
});

test("putting an entry back twice, or one Now already holds, changes nothing", () => {
  const client = seeded();
  const spot = takeFromNow(client, one.occurrence_id)!;
  putBackInNow(client, spot);
  putBackInNow(client, spot);
  expect(client.getQueryData<Now>(taskKeys.now)!.due_today).toEqual([one]);
});

test("taking an entry Now does not hold, or taking from no Now at all, gives nothing", () => {
  expect(takeFromNow(seeded(), id("c", 99))).toBeNull();
  expect(takeFromNow(new QueryClient(), one.occurrence_id)).toBeNull();
});

test("a signal that tasks changed marks Now and every task entry out of date", async () => {
  const client = seeded();
  client.setQueryData(taskKeys.one("a"), { id: "a" });
  client.setQueryData(["member", "any", "rooms"], []);
  applyTasksChanged(client);
  await Promise.resolve();
  const stale = (key: readonly unknown[]) => client.getQueryState(key)!.isInvalidated;
  expect(stale(taskKeys.now)).toBe(true);
  expect(stale(taskKeys.one("a"))).toBe(true);
  expect(stale(["member", "any", "rooms"])).toBe(false);
});

test("a refusal is known by its code, and a limit by its status", () => {
  expect(refusalOf(new ServerMessage("x", 409, "cannot_undo"))).toBe("cannot_undo");
  expect(refusalOf(new ServerMessage("x", 422, "invalid_title"))).toBe("invalid_title");
  expect(refusalOf(new ServerMessage("x", 429))).toBe("too_many_requests");
  expect(refusalOf(new ServerMessage("x", 500, "something_else"))).toBe("failed");
  expect(refusalOf(new Error("network"))).toBe("failed");
});
