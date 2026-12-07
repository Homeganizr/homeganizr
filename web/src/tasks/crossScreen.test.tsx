import { useEffect, useMemo, type ReactNode } from "react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { act, render } from "@testing-library/react";
import { vi } from "vitest";
import { useUndoWindow, type UndoWindow } from "../screens/Now/useUndoWindow";
import { emptyNow, entry, upcoming, upcomingEntry, type Now, type NowEntry } from "../test/tasks";
import { intentsOf, nowSections, taskKeys, type NowSection, upcomingKey, useBusyOccurrences, useNow, useUpcoming, type UpcomingEntry } from "./queries";

/**
 * One occurrence on two screens: a one-off task with a deadline (D, on Saturday 11 December) is on Now under Any time
 * and on Upcoming on its deadline day, and both rows are the same occurrence. The member acts on it on one screen and
 * goes to the other, during the Undo period and after it, with the answers and the reads held or failing. Each screen is
 * drawn by the hooks it uses (the undo window, the busy controls) and dropped when left, as the router does.
 *
 * Invariants: D is never shown on either screen as open and free while this window has a write about it on its way, or
 * after it was completed and before an undo; no press sends a second request; and at rest each screen shows what a fresh
 * read returns, with no intent left behind.
 */

const deadline = { kind: "oneOff", when: { mode: "deadline", date: "2026-12-11" } } as const;
const x = entry(1, "X");
const d = entry(2, "D", { date: "2026-12-11", schedule: deadline });
const dRow = upcomingEntry(2, "D", { deadline: true, schedule: deadline });
const y = upcomingEntry(3, "Y");

const json = (status: number, body: unknown) => new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
const noContent = () => new Response(null, { status: 204 });

/** The server: whether D is open; the completion and the undo answered at once or held; Now's reads answered, held or failing. */
function fakeServer() {
  const server = { open: true, holdComplete: false, holdUndo: false, nowReads: "answer" as "answer" | "hold" | "fail" };
  const posts: string[] = [];
  const held: { complete?: () => void; undo?: () => void; now: (() => void)[] } = { now: [] };
  const nowAnswer = (): Now => ({ ...emptyNow(), any_time: server.open ? [x, d] : [x] });
  const upcomingAnswer = () => upcoming([...(server.open ? [{ date: "2026-12-11", entries: [dRow] }] : []), { date: "2026-12-12", entries: [y] }]);
  const fetch = vi.spyOn(globalThis, "fetch").mockImplementation(async (input) => {
    const request = input as Request;
    const path = new URL(request.url).pathname;
    const answer = new Promise<Response>((resolve) => {
      if (path === "/api/v1/now") {
        if (server.nowReads === "fail") return resolve(json(503, { code: "unavailable", message: "Busy." }));
        const then = nowAnswer();
        if (server.nowReads === "hold") return void held.now.push(() => resolve(json(200, then)));
        return resolve(json(200, then));
      }
      if (path === "/api/v1/upcoming") return resolve(json(200, upcomingAnswer()));
      posts.push(path);
      if (path.endsWith("/complete")) {
        const done = () => {
          server.open = false;
          resolve(json(200, {}));
        };
        return server.holdComplete ? void (held.complete = done) : done();
      }
      if (path.endsWith("/undo")) {
        const done = () => {
          server.open = true;
          resolve(noContent());
        };
        return server.holdUndo ? void (held.undo = done) : done();
      }
      throw new Error(`unexpected ${path}`);
    });
    return new Promise<Response>((resolve, reject) => {
      const abort = () => reject(new DOMException("The operation was aborted.", "AbortError"));
      if (request.signal.aborted) return abort();
      request.signal.addEventListener("abort", abort, { once: true });
      answer.then(resolve, reject);
    });
  });
  return {
    server,
    posts,
    nowAnswer,
    upcomingAnswer,
    answerComplete: () => held.complete?.(),
    answerUndo: () => held.undo?.(),
    releaseNowReads: () => held.now.splice(0).forEach((release) => release()),
    restore: () => fetch.mockRestore(),
  };
}

const quiet = { onActed: () => undefined, onNext: () => undefined, onBack: () => undefined, onLeft: () => undefined, onNote: () => undefined };

type Probe<E extends { occurrence_id?: string; title: string }, G extends string> = { window: UndoWindow<E, G>; busy: ReadonlySet<string>; ready: boolean };
const probes: { now?: Probe<NowEntry, NowSection>; upcoming?: Probe<UpcomingEntry, string> } = {};
const noGroups: readonly string[] = [];

/** Hands what the screen's hooks give to the test, after each drawing. */
function useReport(report: () => void) {
  useEffect(report);
}

function NowProbe() {
  const now = useNow();
  const lists = useMemo(() => (now.data ? { due_today: now.data.due_today, still_open: now.data.still_open, any_time: now.data.any_time } : undefined), [now.data]);
  const window = useUndoWindow(lists, nowSections, (one: NowEntry) => one.occurrence_id, "now", quiet);
  const busy = useBusyOccurrences();
  useReport(() => void (probes.now = { window, busy, ready: !!now.data }));
  return null;
}
function UpcomingProbe() {
  const view = useUpcoming();
  const lists = useMemo(() => (view.data ? Object.fromEntries(view.data.days.map((day) => [day.date, day.entries])) : undefined), [view.data]);
  const window = useUndoWindow<UpcomingEntry, string>(lists, noGroups, upcomingKey, "upcoming", quiet);
  const busy = useBusyOccurrences();
  useReport(() => void (probes.upcoming = { window, busy, ready: !!view.data }));
  return null;
}
function Screen({ name }: { name: "now" | "upcoming" }) {
  return name === "now" ? <NowProbe /> : <UpcomingProbe />;
}

/** Each row: its title, `*` while it waits out its undo window, `~` while it is busy (shown, its controls doing nothing). */
function mark(busy: ReadonlySet<string>, item: { entry: { occurrence_id?: string; title: string }; pending?: unknown }) {
  return `${item.entry.title}${item.pending ? "*" : item.entry.occurrence_id && busy.has(item.entry.occurrence_id) ? "~" : ""}`;
}
const shownNow = () => (probes.now ? probes.now.window.items.any_time.map((item) => mark(probes.now!.busy, item)).join(" ") : "");
const shownUpcoming = () =>
  probes.upcoming
    ? Object.keys(probes.upcoming.window.items)
        .sort()
        .flatMap((date) => probes.upcoming!.window.items[date]!.map((item) => mark(probes.upcoming!.busy, item)))
        .join(" ")
    : "";

beforeEach(() => vi.useFakeTimers({ toFake: ["setTimeout", "clearTimeout"] }));
afterEach(() => vi.useRealTimers());

const flush = async () => {
  for (let i = 0; i < 4; i++) {
    await act(() => new Promise((resolve) => setImmediate(resolve)));
    await act(() => vi.advanceTimersByTimeAsync(0));
  }
};
const wait = async (ms: number) => {
  await act(() => vi.advanceTimersByTimeAsync(ms));
  await flush();
};

async function mount(first: "now" | "upcoming") {
  const fake = fakeServer();
  const client = new QueryClient();
  const wrapper = ({ children }: { children: ReactNode }) => <QueryClientProvider client={client}>{children}</QueryClientProvider>;
  delete probes.now;
  delete probes.upcoming;
  const view = render(<Screen name={first} />, { wrapper });
  const go = async (name: "now" | "upcoming") => {
    if (name === "now") delete probes.upcoming;
    else delete probes.now;
    view.rerender(<Screen name={name} />);
    await flush();
  };
  await flush();
  const completes = () => fake.posts.filter((path) => path.endsWith("/complete")).length;
  const undos = () => fake.posts.filter((path) => path.endsWith("/undo")).length;
  /** At rest: no read on its way, no intent left, and the screen shows what a fresh read returns. */
  const atRest = async (screen: "now" | "upcoming") => {
    await wait(10_000);
    await act(() => client.refetchQueries());
    await flush();
    expect(client.isFetching()).toBe(0);
    expect(intentsOf(client).size).toBe(0);
    if (screen === "now") expect(shownNow()).toBe(fake.nowAnswer().any_time.map((one) => one.title).join(" "));
    else expect(shownUpcoming()).toBe(fake.upcomingAnswer().days.flatMap((day) => day.entries.map((one) => (one.task_id === dRow.task_id ? "D" : "Y"))).join(" "));
    view.unmount();
    client.clear();
    fake.restore();
  };
  return { ...fake, client, go, completes, undos, atRest };
}

const upcomingD = () => probes.upcoming!.window.items["2026-12-11"]!.find((item) => item.entry.title === "D")!.entry as UpcomingEntry & { occurrence_id: string };

describe("acted on from Upcoming, seen on Now", () => {
  test("Now's snapshot from before the completion is not shown again by Upcoming's refresh, while Now's own read is held", async () => {
    const t = await mount("now");
    expect(shownNow()).toBe("X D");
    await t.go("upcoming");
    expect(shownUpcoming()).toBe("D Y");
    act(() => probes.upcoming!.window.complete(upcomingD(), "2026-12-11"));
    await flush(); // answered, and Upcoming read again without D
    expect(t.client.getQueryState(taskKeys.upcoming)?.dataUpdateCount).toBeGreaterThan(1);
    await wait(7000); // the Undo period ends
    expect(shownUpcoming()).toBe("Y");
    t.server.nowReads = "hold";
    await t.go("now");
    expect(shownNow()).toBe("X"); // the cached Now still has D: the intent still counts over it
    t.releaseNowReads();
    await flush();
    expect(shownNow()).toBe("X");
    expect(t.completes()).toBe(1);
    t.server.nowReads = "answer";
    await t.atRest("now");
  });

  test("the same, with Now's read failing", async () => {
    const t = await mount("now");
    await t.go("upcoming");
    act(() => probes.upcoming!.window.complete(upcomingD(), "2026-12-11"));
    await flush();
    await wait(7000);
    t.server.nowReads = "fail";
    await t.go("now");
    await wait(10_000); // the read and its retries fail
    expect(t.client.getQueryState(taskKeys.now)?.status).toBe("error");
    expect(shownNow()).toBe("X");
    expect(t.completes()).toBe(1);
    t.server.nowReads = "answer";
    await t.atRest("now");
  });

  test("during the Undo period, with the completion held: D is not on Now, and coming back to Upcoming sends nothing more", async () => {
    const t = await mount("upcoming");
    t.server.holdComplete = true;
    act(() => probes.upcoming!.window.complete(upcomingD(), "2026-12-11"));
    await flush();
    expect(shownUpcoming()).toBe("D* Y");
    await t.go("now");
    expect(shownNow()).toBe("X");
    await t.go("upcoming");
    expect(shownUpcoming()).toBe("Y"); // the window belonged to the screen that was left; D is still being completed
    t.answerComplete();
    await flush();
    await wait(7000);
    await t.go("now");
    expect(shownNow()).toBe("X");
    expect(t.completes()).toBe(1);
    await t.atRest("now");
  });

  test("Undo pressed on Upcoming and held: on Now, D is busy, a press sends nothing, and it is free once the undo is answered", async () => {
    const t = await mount("now"); // Now's snapshot, with D, is kept while the member is on Upcoming
    await t.go("upcoming");
    act(() => probes.upcoming!.window.complete(upcomingD(), "2026-12-11"));
    await flush();
    t.server.holdUndo = true;
    act(() => probes.upcoming!.window.undo(dRow.occurrence_id!));
    await flush();
    expect(shownUpcoming()).toBe("D~ Y");
    t.server.nowReads = "hold";
    await t.go("now");
    expect(shownNow()).toBe("X D~");
    act(() => probes.now!.window.complete(d, "any_time"));
    act(() => probes.now!.window.discard(d, "any_time"));
    await flush();
    expect(shownNow()).toBe("X D~");
    expect([t.completes(), t.undos(), t.posts.length]).toEqual([1, 1, 2]);
    t.answerUndo();
    t.server.nowReads = "answer";
    t.releaseNowReads();
    await flush();
    expect(shownNow()).toBe("X D");
    await t.atRest("now");
  });
});

describe("acted on from Now, seen on Upcoming", () => {
  test("during the Undo period, with the completion held, and after it: D is not on Upcoming", async () => {
    const t = await mount("now");
    t.server.holdComplete = true;
    act(() => probes.now!.window.complete(d, "any_time"));
    await flush();
    expect(shownNow()).toBe("X D*");
    await t.go("upcoming");
    expect(shownUpcoming()).toBe("Y"); // the server still has D open: the intent says otherwise
    t.answerComplete();
    await flush();
    expect(shownUpcoming()).toBe("Y");
    await wait(7000);
    expect(shownUpcoming()).toBe("Y");
    await t.go("now");
    expect(shownNow()).toBe("X");
    expect(t.completes()).toBe(1);
    await t.atRest("now");
  });

  test("Undo pressed on Now and held: on Upcoming, D is not open and free, and it is back once the undo is answered", async () => {
    const t = await mount("now");
    act(() => probes.now!.window.complete(d, "any_time"));
    await flush();
    t.server.holdUndo = true;
    act(() => probes.now!.window.undo(d.occurrence_id));
    await flush();
    expect(shownNow()).toBe("X D~");
    await t.go("upcoming");
    // Upcoming is read afresh: the server has D completed, and this window's undo of it is not answered yet.
    expect(shownUpcoming()).toBe("Y");
    expect([t.completes(), t.undos()]).toEqual([1, 1]);
    t.answerUndo();
    await flush();
    expect(shownUpcoming()).toBe("D Y");
    expect(t.posts).toHaveLength(2);
    await t.atRest("upcoming");
  });
});
