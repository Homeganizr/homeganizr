import type { ReactNode } from "react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { act, renderHook } from "@testing-library/react";
import { vi } from "vitest";
import { useUndoWindow } from "../screens/Now/useUndoWindow";
import { entry, emptyNow, type Now } from "../test/tasks";
import { taskKeys, useNow, type NowSection } from "./queries";

/**
 * Every order of the events that can reach Now while a completion is on its way, checked against what a fresh read
 * would say rather than against a scenario. Now holds X, A and B (Any time); a read of Now is on its way, started
 * before anything happened; the member completes A. Then each event happens, in every order:
 *
 * - C: the completion is answered: carried out, refused because A was handled elsewhere a moment before (A is gone
 *   from the server), or refused by the request limit (A is still open)
 * - U: the member presses Undo (nothing happens if A's row has left its window, or was refused, by then)
 * - V: the undo is answered: carried out, refused as too late, or not carried out by a server busy for a moment (503)
 *   (only after U; an undo waits for the completion, so if V comes first, the undo is answered as soon as it is sent)
 * - T: the 6 seconds end
 * - L: the live `tasks.changed` arrives, and the read it starts is answered at once with what the server holds then
 * - R: the read that was on its way from the start lands, with what the server held when it started; or fails
 *
 * In half the cases every later read fails too (the connection is poor). The server's state changes only when it
 * answers a write, as the server publishes and answers after it has written.
 *
 * Invariants: while an undo is pressed and not answered, A is on the list, open, in its place; while the completion is
 * on its way and no undo is pressed, A is never shown as open; and once nothing is in flight, what is on screen is
 * exactly what a fresh read returns now, in the server's order.
 */

type Complete = "ok" | "taken" | "limited";
type Undo = "ok" | "late" | "busy";
type Event = "C" | "U" | "V" | "T" | "L" | "R";
type Case = { events: Event[]; complete: Complete; undo: Undo; read: "lands" | "fails"; poor: boolean };

const x = entry(1, "X");
const a = entry(2, "A");
const b = entry(3, "B");
const section: NowSection = "any_time";
const start: Now = { ...emptyNow(), any_time: [x, a, b] };

function permutations<T>(items: T[]): T[][] {
  if (items.length <= 1) return [items];
  return items.flatMap((item, i) => permutations([...items.slice(0, i), ...items.slice(i + 1)]).map((rest) => [item, ...rest]));
}

function cases(): Case[] {
  const all: Case[] = [];
  for (const order of permutations<Event>(["C", "U", "V", "T", "L", "R"])) {
    if (order.indexOf("V") < order.indexOf("U")) continue;
    for (const complete of ["ok", "taken", "limited"] as const)
      for (const undo of ["ok", "late", "busy"] as const)
        for (const read of ["lands", "fails"] as const) for (const poor of [false, true]) all.push({ events: order, complete, undo, read, poor });
  }
  return all;
}

const json = (status: number, body: unknown) => new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
/** Lets every answer, and the query cache's notices (sent on a zero timeout), reach the screen. */
const settle = async () => {
  for (let i = 0; i < 4; i++) {
    await act(() => new Promise((resolve) => setImmediate(resolve)));
    await act(() => vi.advanceTimersByTimeAsync(0));
  }
};

async function run({ events, complete, undo, read, poor }: Case) {
  const server = { open: true };
  /** What the server would list now: A in its place while it is open. */
  const fresh = (): Now => ({ ...start, any_time: server.open ? [x, a, b] : [x, b] });
  const answers: Partial<Record<"C" | "V" | "R", () => void>> = {};
  let reads = 0;
  /** V came before the undo was sent (it waits for the completion): the undo is answered as soon as it arrives. */
  let undoAnswerDue = false;

  const fetch = vi.spyOn(globalThis, "fetch").mockImplementation(async (input) => {
    const request = input as Request;
    const path = new URL(request.url).pathname;
    const answer = new Promise<Response>((resolve) => {
      if (request.method === "GET" && path === "/api/v1/now") {
        reads += 1;
        if (reads === 2) {
          const then = fresh(); // the read on its way from the start: what the server held when it started
          return void (answers.R = () => resolve(read === "lands" ? json(200, then) : json(503, { code: "unavailable", message: "Busy." })));
        }
        return resolve(reads > 2 && poor ? json(503, { code: "unavailable", message: "Busy." }) : json(200, fresh()));
      }
      if (path.endsWith("/complete")) {
        return void (answers.C = () => {
          if (complete === "ok" || complete === "taken") server.open = false;
          resolve(
            complete === "ok"
              ? new Response(null, { status: 204 })
              : complete === "taken"
                ? json(409, { code: "occurrence_not_open", message: "Handled." })
                : json(429, { code: "too_many_requests", message: "Slow down." }),
          );
        });
      }
      if (path.endsWith("/undo")) {
        answers.V = () => {
          if (undo === "ok") server.open = true;
          resolve(
            undo === "ok"
              ? new Response(null, { status: 204 })
              : undo === "late"
                ? json(409, { code: "cannot_undo", message: "Too late." })
                : json(503, { code: "unavailable", message: "Busy." }),
          );
        };
        if (undoAnswerDue) answers.V();
        return;
      }
      throw new Error(`unexpected ${request.method} ${path}`);
    });
    return new Promise<Response>((resolve, reject) => {
      const abort = () => reject(new DOMException("The operation was aborted.", "AbortError"));
      if (request.signal.aborted) return abort();
      request.signal.addEventListener("abort", abort, { once: true });
      answer.then(resolve, reject);
    });
  });

  const client = new QueryClient();
  const wrapper = ({ children }: { children: ReactNode }) => <QueryClientProvider client={client}>{children}</QueryClientProvider>;
  const quiet = { onActed: () => undefined, onBack: () => undefined, onLeft: () => undefined, onNote: () => undefined };
  const view = renderHook(
    () => {
      const now = useNow();
      return useUndoWindow(now.data, quiet);
    },
    { wrapper },
  );
  while (!client.getQueryData(taskKeys.now)) await settle(); // the first read has landed: X, A and B are on screen
  void client.refetchQueries({ queryKey: taskKeys.now, exact: true }); // the read on its way from the start
  await settle();

  const shown = () => view.result.current.items[section].map((item) => `${item.entry.title}${item.pending ? "*" : ""}`);
  const broken: string[] = [];
  const check = (why: string, ok: boolean) => void (ok || broken.push(`${why}: ${shown().join(" ")}`));

  if (shown().join(" ") !== "X A B") broken.push(`the start is not X A B: ${shown().join(" ")}`);
  act(() => view.result.current.complete(a, section));
  await settle();
  let pressed = false;
  const answered = { C: false, V: false };
  for (const event of events) {
    if (event === "C" || event === "R") answers[event]?.();
    if (event === "V") {
      if (answers.V) answers.V();
      else undoAnswerDue = true;
    }
    if (event === "U") {
      const hadRow = view.result.current.items[section].some((item) => item.entry.occurrence_id === a.occurrence_id && item.pending);
      act(() => view.result.current.undo(a.occurrence_id));
      pressed = hadRow;
    }
    if (event === "L") void client.invalidateQueries({ queryKey: taskKeys.now });
    if (event === "T") await act(() => vi.advanceTimersByTimeAsync(7000));
    await settle();
    if (event === "C") answered.C = true;
    if (event === "V") answered.V = true;
    // A pressed undo shows A open, in its place, until it is answered (and while the completion is still on its way).
    if (pressed && !(answered.V && answers.V) && (complete === "ok" || !answered.C)) check(`after ${event}, the undo is waiting`, shown().join(" ") === "X A B");
    if (!pressed && !answered.C) check(`after ${event}, the completion is on its way`, !shown().includes("A"));
  }
  // Retries of failed reads, and anything else waiting on a timer.
  for (let i = 0; i < 5; i++) await act(() => vi.advanceTimersByTimeAsync(10_000));
  await settle();
  const busy = client.isFetching() + (pressed && !answers.V && complete === "ok" ? 1 : 0);
  const expected = fresh().any_time.map((item) => item.title).join(" ");
  if (busy) broken.push("a read was still on its way");
  check(`at rest, a fresh read says ${expected}`, shown().join(" ") === expected);
  view.unmount();
  client.clear();
  fetch.mockRestore();
  return broken;
}

beforeEach(() => vi.useFakeTimers({ toFake: ["setTimeout", "clearTimeout"] }));
afterEach(() => vi.useRealTimers());

test("every order of the events around a completion, its undo, the window, live signals and reads ends on what the server holds", async () => {
  const all = cases();
  const broken: string[] = [];
  for (const c of all) {
    const name = `${c.events.join(" ")} | complete ${c.complete}, undo ${c.undo}, early read ${c.read}${c.poor ? ", later reads fail" : ""}`;
    for (const why of await run(c)) broken.push(`${name}: ${why}`);
  }
  expect(broken.slice(0, 20)).toEqual([]);
  expect(all.length).toBe(12_960); // so that a change to the events is seen
}, 600_000);
