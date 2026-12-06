import { QueryClient } from "@tanstack/react-query";
import { entry, emptyNow, id } from "../test/tasks";
import { applyTasksChanged, laidIn, refusalOf, taskKeys, withIntents, type Now } from "./queries";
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

const ids = (list: { occurrence_id: string }[]) => list.map((item) => item.occurrence_id);
const laid = (list: string[], extra: [string, string[]][]) =>
  laidIn(list, (x) => x, extra.map(([id, order]) => ({ id, item: id, order })));

test("a row laid back goes after the nearest row that came before it, else before the nearest that came after", () => {
  expect(laid(["a", "c"], [["b", ["a", "b", "c"]]])).toEqual(["a", "b", "c"]);
  expect(laid(["c"], [["b", ["a", "b", "c"]]])).toEqual(["b", "c"]);
  expect(laid(["a"], [["b", ["a", "b", "c"]]])).toEqual(["a", "b"]);
  expect(laid([], [["b", ["a", "b", "c"]]])).toEqual(["b"]);
  // the rest keeps the server's order, whatever the order recorded
  expect(laid(["c", "a"], [["b", ["a", "b", "c"]]])).toEqual(["c", "a", "b"]);
});

test("two rows laid back keep their order, whichever is laid first", () => {
  // A was discarded, then B (A still shown in its window): both orders were recorded with both rows.
  expect(laid(["c"], [["a", ["a", "b", "c"]], ["b", ["a", "b", "c"]]])).toEqual(["a", "b", "c"]);
  expect(laid(["c"], [["b", ["a", "b", "c"]], ["a", ["a", "b", "c"]]])).toEqual(["a", "b", "c"]);
});

test("a row already in the list is not doubled: it moves to where it was shown", () => {
  expect(laid(["b", "a", "c"], [["b", ["a", "b", "c"]]])).toEqual(["a", "b", "c"]);
});

test("with no intent, Now is the snapshot itself", () => {
  const snapshot = now();
  expect(withIntents(snapshot, new Map())).toBe(snapshot);
});

test("an intent counts while a write is on its way, and over a snapshot read before the last write settled", () => {
  const snapshot = now();
  const intent = { entry: one, section: "due_today" as const, order: [one.occurrence_id], want: "gone" as const, after: null };
  expect(ids(withIntents(snapshot, new Map([[one.occurrence_id, { ...intent, inFlight: 1 }]])).due_today)).toEqual([]);
  // settled when 3 reads had started: a snapshot with no number (set by hand) is older, and the intent counts
  expect(ids(withIntents(snapshot, new Map([[one.occurrence_id, { ...intent, inFlight: 0, after: 3 }]])).due_today)).toEqual([]);
  // an intent to bring an entry back lays it in its place when the snapshot lacks it
  const without: Now = { ...snapshot, still_open: [], any_time: [three] };
  const back = { entry: two, section: "any_time" as const, order: [two.occurrence_id, three.occurrence_id], want: "open" as const, inFlight: 1, after: null };
  expect(ids(withIntents(without, new Map([[two.occurrence_id, back]])).any_time)).toEqual([two.occurrence_id, three.occurrence_id]);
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
