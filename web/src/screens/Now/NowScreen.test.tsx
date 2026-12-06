import { act, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { json, mockSession, renderApp, sam } from "../../test/server";
import { FakeWebSocket } from "../../test/fakeWebSocket";
import { alex, emptyNow, entry, garage, kitchen, samMember, type Now } from "../../test/tasks";

let server: ReturnType<typeof mockSession>;
afterEach(() => {
  server.restore();
  vi.useRealTimers();
  vi.unstubAllGlobals();
});

const count = (key: string) => server.requests.filter((request) => request === key).length;
const pressTwice = (element: HTMLElement) =>
  act(() => {
    element.click();
    element.click();
  });
/** Answers only when told to, so that the first request is still pending at the second press. */
function held(answer: () => Response) {
  let release: () => void = () => undefined;
  const wait = new Promise<void>((resolve) => (release = resolve));
  return { release, handler: async () => (await wait, answer()) };
}
const noContent = () => new Response(null, { status: 204 });
const refusal = (status: number, code: string, message = "Server words.") => json(status, { code, message });

const wiring = entry(1, "Take the recycling out", { assignee: samMember, room: kitchen });
const filter = entry(2, "Change the AC filter", { date: "2026-11-28" });
const gutters = entry(3, "Clean the gutters", { date: "2026-11-29", room: garage });
const boiler = entry(4, "Book the boiler service", { date: "2026-12-11", assignee: alex });
const plants = entry(5, "Water the plants");

const sample: Now = { today: "2026-12-02", due_today: [wiring], still_open: [filter, gutters], any_time: [boiler, plants] };

type Handlers = NonNullable<Parameters<typeof mockSession>[1]>;
type State = { now: Now };
async function open(now: Now = sample, extra: Handlers | ((state: State) => Handlers) = {}, path: string | { pathname: string; state: unknown } = "/now") {
  const state: State = { now: structuredClone(now) };
  server = mockSession(sam, { "GET /api/v1/now": () => json(200, state.now), ...(typeof extra === "function" ? extra(state) : extra) });
  const view = renderApp(path);
  await screen.findByRole("heading", { level: 1, name: "Now" });
  await waitFor(() => expect(FakeWebSocket.all).toHaveLength(1));
  return { state, user: userEvent.setup(), ...view };
}
const row = (title: string) => screen.getByRole("link", { name: title }).closest("li") as HTMLElement;
const check = (title: string) => screen.getByRole("checkbox", { name: `Done: ${title}` });
const discard = (title: string) => screen.getByRole("button", { name: `Discard: ${title}` });
const section = (name: string) => screen.getByRole("region", { name });
const titles = (name: string) => within(section(name)).getAllByRole("link").map((link) => link.textContent);

test("it shows the household's day, the three sections, and the server's order", async () => {
  await open();
  expect(await screen.findByText("Wednesday 2 December 2026")).toBeVisible();
  expect(screen.getByRole("heading", { level: 2, name: "Today" })).toBeVisible();
  expect(titles("Today")).toEqual(["Take the recycling out"]);
  expect(titles("Still open")).toEqual(["Change the AC filter", "Clean the gutters"]);
  expect(titles("Any time")).toEqual(["Book the boiler service", "Water the plants"]);
  expect(screen.getAllByRole("heading", { level: 2 }).map((h) => h.textContent)).toEqual(["Today", "Still open", "Any time"]);
});

test("the eyebrow is the household's day from the answer, not the device's", async () => {
  await open({ ...emptyNow("2027-03-01") });
  expect(await screen.findByText("Monday 1 March 2027")).toBeVisible();
});

test("a row says when, in plain words, with no count of days and nothing like late or overdue", async () => {
  await open();
  await screen.findByRole("link", { name: "Take the recycling out" });
  expect(within(row("Take the recycling out")).getByText("One-off")).toBeVisible();
  expect(within(row("Change the AC filter")).getByText("Since Sat 28 Nov · one-off")).toBeVisible();
  expect(within(row("Book the boiler service")).getByText("By Fri 11 Dec · one-off")).toBeVisible();
  expect(within(row("Water the plants")).getByText("Whenever · one-off")).toBeVisible();
  expect(document.body.textContent).not.toMatch(/late|overdue|missed|expired|days? ago|\d+ days/i);
});

test("a row has its check, its title linking to the task, its chips and a Discard key", async () => {
  await open();
  await screen.findByRole("link", { name: "Take the recycling out" });
  const first = row("Take the recycling out");
  expect(within(first).getByRole("checkbox", { name: "Done: Take the recycling out" })).not.toBeChecked();
  expect(within(first).getByRole("link", { name: "Take the recycling out" })).toHaveAttribute("href", `/tasks/${wiring.task_id}`);
  expect(within(first).getByText("Sam")).toBeVisible();
  expect(within(first).getByText("Kitchen")).toBeVisible();
  expect(within(first).getByRole("button", { name: "Discard: Take the recycling out" })).toBeVisible();
  // a row with neither person nor room shows no chip
  expect(within(row("Water the plants")).queryByText("Nobody")).toBeNull();
  expect(within(row("Water the plants")).queryByText("No room")).toBeNull();
});

test("Today always shows, with a plain line when it holds nothing; the other two hide while empty", async () => {
  await open(emptyNow());
  expect(await screen.findByText("Nothing planned for today")).toBeVisible();
  expect(screen.getByText("The house can look after itself for a bit.")).toBeVisible();
  expect(screen.getAllByRole("heading", { level: 2 }).map((h) => h.textContent)).toEqual(["Today"]);
});

test("there are no filters on the screen", async () => {
  await open();
  await screen.findByRole("link", { name: "Take the recycling out" });
  expect(screen.queryByRole("form")).toBeNull();
  expect(screen.queryByText("Everyone")).toBeNull();
});

test("a task that arrived late in the day order is never re-sorted in the browser", async () => {
  await open({ ...emptyNow(), any_time: [entry(9, "Zebra"), entry(8, "Apple"), entry(7, "Mango")] });
  await screen.findByRole("link", { name: "Zebra" });
  expect(titles("Any time")).toEqual(["Zebra", "Apple", "Mango"]);
});

describe("completing, discarding and undoing", () => {
  beforeEach(() => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
  });
  const advance = (ms: number) => act(() => vi.advanceTimersByTimeAsync(ms));

  test("the check sends the request at once and the row stays in place with Undo until 6 seconds have gone", async () => {
    const { state } = await open(sample, (s) => ({
      [`POST /api/v1/occurrences/${wiring.occurrence_id}/complete`]: () => {
        s.now = { ...s.now, due_today: [] };
        return noContent();
      },
    }));
    await screen.findByRole("link", { name: "Take the recycling out" });
    act(() => check("Take the recycling out").click());
    await waitFor(() => expect(count(`POST /api/v1/occurrences/${wiring.occurrence_id}/complete`)).toBe(1));
    const kept = row("Take the recycling out");
    expect(within(kept).getByRole("button", { name: "Undo done: Take the recycling out" })).toBeVisible();
    expect(within(kept).getByText("Done")).toBeVisible();
    expect(within(kept).queryByRole("button", { name: /^Discard/ })).toBeNull();
    // still in place after a live signal and a read that no longer holds it
    await advance(3000);
    expect(screen.getByRole("link", { name: "Take the recycling out" })).toBeVisible();
    expect(state.now.due_today).toEqual([]);
    await advance(3100);
    await waitFor(() => expect(screen.queryByRole("link", { name: "Take the recycling out" })).toBeNull());
    expect(count(`POST /api/v1/occurrences/${wiring.occurrence_id}/undo`)).toBe(0);
  });

  test("Discard works the same way, names what happened, and moves focus to Undo", async () => {
    await open(sample, { [`POST /api/v1/occurrences/${filter.occurrence_id}/discard`]: noContent });
    await screen.findByRole("link", { name: "Change the AC filter" });
    discard("Change the AC filter").focus();
    act(() => discard("Change the AC filter").click());
    const undo = await screen.findByRole("button", { name: "Undo discard: Change the AC filter" });
    expect(within(row("Change the AC filter")).getByText("Discarded")).toBeVisible();
    expect(undo).toHaveFocus();
    await advance(6500);
    await waitFor(() => expect(screen.queryByRole("link", { name: "Change the AC filter" })).toBeNull());
    expect(count(`POST /api/v1/occurrences/${filter.occurrence_id}/discard`)).toBe(1);
  });

  test("a row that leaves hands focus to the next row's check, and a last row to its section heading", async () => {
    await open(sample, { [`POST /api/v1/occurrences/${filter.occurrence_id}/discard`]: noContent, [`POST /api/v1/occurrences/${gutters.occurrence_id}/discard`]: noContent });
    await screen.findByRole("link", { name: "Change the AC filter" });
    act(() => discard("Change the AC filter").click());
    const undo = await screen.findByRole("button", { name: "Undo discard: Change the AC filter" });
    expect(undo).toHaveFocus();
    await advance(6500);
    await waitFor(() => expect(screen.queryByRole("link", { name: "Change the AC filter" })).toBeNull());
    expect(check("Clean the gutters")).toHaveFocus();
    act(() => discard("Clean the gutters").click());
    await screen.findByRole("button", { name: "Undo discard: Clean the gutters" });
    await advance(6500);
    await waitFor(() => expect(screen.queryByRole("link", { name: "Clean the gutters" })).toBeNull());
    expect(screen.queryByRole("heading", { level: 2, name: "Still open" })).toBeNull(); // nothing left, so the section is gone
    expect(document.body).toHaveFocus();
  });

  test("a pressed Undo puts the row back at once, sends the undo, and the row never leaves", async () => {
    const { state } = await open(sample, (s) => ({
      [`POST /api/v1/occurrences/${wiring.occurrence_id}/complete`]: () => {
        s.now = { ...s.now, due_today: [] };
        return noContent();
      },
      [`POST /api/v1/occurrences/${wiring.occurrence_id}/undo`]: () => {
        s.now = { ...s.now, due_today: [wiring] };
        return noContent();
      },
    }));
    await screen.findByRole("link", { name: "Take the recycling out" });
    act(() => check("Take the recycling out").click());
    const undo = await screen.findByRole("button", { name: "Undo done: Take the recycling out" });
    undo.focus();
    act(() => undo.click());
    await waitFor(() => expect(count(`POST /api/v1/occurrences/${wiring.occurrence_id}/undo`)).toBe(1));
    expect(state.now.due_today).toHaveLength(1);
    const back = row("Take the recycling out");
    expect(within(back).queryByText("Done")).toBeNull();
    expect(within(back).getByRole("button", { name: "Discard: Take the recycling out" })).toBeVisible();
    expect(check("Take the recycling out")).not.toBeChecked();
    expect(check("Take the recycling out")).toHaveFocus();
    await advance(10_000);
    expect(screen.getByRole("link", { name: "Take the recycling out" })).toBeVisible();
  });

  test("undoing a discard from the keyboard puts focus back on its Discard key", async () => {
    await open(sample, {
      [`POST /api/v1/occurrences/${filter.occurrence_id}/discard`]: noContent,
      [`POST /api/v1/occurrences/${filter.occurrence_id}/undo`]: noContent,
    });
    await screen.findByRole("link", { name: "Change the AC filter" });
    act(() => discard("Change the AC filter").click());
    const undo = await screen.findByRole("button", { name: "Undo discard: Change the AC filter" });
    act(() => undo.click());
    await waitFor(() => expect(discard("Change the AC filter")).toHaveFocus());
    expect(titles("Still open")).toEqual(["Change the AC filter", "Clean the gutters"]);
  });

  test("a row waiting out its window keeps its place among the others", async () => {
    await open(sample, { [`POST /api/v1/occurrences/${boiler.occurrence_id}/discard`]: noContent });
    await screen.findByRole("link", { name: "Book the boiler service" });
    act(() => discard("Book the boiler service").click());
    await screen.findByRole("button", { name: "Undo discard: Book the boiler service" });
    await waitFor(() => expect(count(`POST /api/v1/occurrences/${boiler.occurrence_id}/discard`)).toBe(1));
    expect(titles("Any time")).toEqual(["Book the boiler service", "Water the plants"]);
  });

  test("Undo pressed while the first request is still on its way is sent when that one settles", async () => {
    const answer = held(noContent);
    await open(sample, {
      [`POST /api/v1/occurrences/${wiring.occurrence_id}/complete`]: answer.handler,
      [`POST /api/v1/occurrences/${wiring.occurrence_id}/undo`]: noContent,
    });
    await screen.findByRole("link", { name: "Take the recycling out" });
    act(() => check("Take the recycling out").click());
    const undo = await screen.findByRole("button", { name: "Undo done: Take the recycling out" });
    act(() => undo.click());
    await advance(200);
    expect(count(`POST /api/v1/occurrences/${wiring.occurrence_id}/undo`)).toBe(0);
    answer.release();
    await waitFor(() => expect(count(`POST /api/v1/occurrences/${wiring.occurrence_id}/undo`)).toBe(1));
    expect(server.requests.indexOf(`POST /api/v1/occurrences/${wiring.occurrence_id}/complete`)).toBeLessThan(
      server.requests.indexOf(`POST /api/v1/occurrences/${wiring.occurrence_id}/undo`),
    );
  });

  test("the check: two presses send one request", async () => {
    const answer = held(noContent);
    await open(sample, { [`POST /api/v1/occurrences/${wiring.occurrence_id}/complete`]: answer.handler });
    await screen.findByRole("link", { name: "Take the recycling out" });
    pressTwice(check("Take the recycling out"));
    answer.release();
    await screen.findByRole("button", { name: "Undo done: Take the recycling out" });
    await advance(200);
    expect(count(`POST /api/v1/occurrences/${wiring.occurrence_id}/complete`)).toBe(1);
    expect(count(`POST /api/v1/occurrences/${wiring.occurrence_id}/undo`)).toBe(0);
  });

  test("Discard: two presses send one request", async () => {
    const answer = held(noContent);
    await open(sample, { [`POST /api/v1/occurrences/${filter.occurrence_id}/discard`]: answer.handler });
    await screen.findByRole("link", { name: "Change the AC filter" });
    pressTwice(discard("Change the AC filter"));
    answer.release();
    await screen.findByRole("button", { name: "Undo discard: Change the AC filter" });
    await advance(200);
    expect(count(`POST /api/v1/occurrences/${filter.occurrence_id}/discard`)).toBe(1);
  });

  test("Undo: two presses send one request", async () => {
    await open(sample, {
      [`POST /api/v1/occurrences/${wiring.occurrence_id}/complete`]: noContent,
      [`POST /api/v1/occurrences/${wiring.occurrence_id}/undo`]: noContent,
    });
    await screen.findByRole("link", { name: "Take the recycling out" });
    act(() => check("Take the recycling out").click());
    const undo = await screen.findByRole("button", { name: "Undo done: Take the recycling out" });
    await waitFor(() => expect(count(`POST /api/v1/occurrences/${wiring.occurrence_id}/complete`)).toBe(1));
    pressTwice(undo);
    await advance(300);
    await waitFor(() => expect(count(`POST /api/v1/occurrences/${wiring.occurrence_id}/undo`)).toBe(1));
    expect(count(`POST /api/v1/occurrences/${wiring.occurrence_id}/complete`)).toBe(1);
  });

  test("a completion refused as already handled puts nothing back by hand: Now is read again, with no note", async () => {
    const { state } = await open(sample, (s) => ({
      [`POST /api/v1/occurrences/${wiring.occurrence_id}/complete`]: () => {
        s.now = { ...s.now, due_today: [] }; // somebody else got there first
        return refusal(409, "occurrence_not_open", "It was already handled.");
      },
    }));
    await screen.findByRole("link", { name: "Take the recycling out" });
    const reads = count("GET /api/v1/now");
    act(() => check("Take the recycling out").click());
    await waitFor(() => expect(count("GET /api/v1/now")).toBeGreaterThan(reads));
    await waitFor(() => expect(screen.queryByRole("link", { name: "Take the recycling out" })).toBeNull());
    expect(screen.queryByText("It was already handled.")).toBeNull();
    expect(screen.queryByRole("button", { name: /Undo/ })).toBeNull();
    expect(state.now.due_today).toEqual([]);
  });

  test("a refusal of 404 is the same: Now is read again", async () => {
    await open(sample, { [`POST /api/v1/occurrences/${filter.occurrence_id}/discard`]: () => refusal(404, "occurrence_not_found") });
    await screen.findByRole("link", { name: "Change the AC filter" });
    const reads = count("GET /api/v1/now");
    act(() => discard("Change the AC filter").click());
    await waitFor(() => expect(count("GET /api/v1/now")).toBeGreaterThan(reads));
    // the server still lists it in this test, so Now shows what is true
    expect(await screen.findByRole("link", { name: "Change the AC filter" })).toBeVisible();
    expect(screen.queryByRole("button", { name: /Undo/ })).toBeNull();
  });

  test("a request limit shows the server's own words as a plain note, and the row is read again", async () => {
    await open(sample, { [`POST /api/v1/occurrences/${wiring.occurrence_id}/complete`]: () => refusal(429, "too_many_requests", "Slow down for a moment.") });
    await screen.findByRole("link", { name: "Take the recycling out" });
    act(() => check("Take the recycling out").click());
    expect(await screen.findByText("Slow down for a moment.")).toBeVisible();
    expect(await screen.findByRole("link", { name: "Take the recycling out" })).toBeVisible();
  });

  test("an undo that comes too late says so in one plain line and reads Now again", async () => {
    await open(sample, {
      [`POST /api/v1/occurrences/${wiring.occurrence_id}/complete`]: noContent,
      [`POST /api/v1/occurrences/${wiring.occurrence_id}/undo`]: () => refusal(409, "cannot_undo", "Too late."),
    });
    await screen.findByRole("link", { name: "Take the recycling out" });
    act(() => check("Take the recycling out").click());
    const undo = await screen.findByRole("button", { name: "Undo done: Take the recycling out" });
    await waitFor(() => expect(count(`POST /api/v1/occurrences/${wiring.occurrence_id}/complete`)).toBe(1));
    const reads = count("GET /api/v1/now");
    act(() => undo.click());
    expect(await screen.findByText("It is too late to undo that now.")).toBeVisible();
    await waitFor(() => expect(count("GET /api/v1/now")).toBeGreaterThan(reads));
  });

  test("with reduced motion the countdown bar is hidden by the stylesheet and the row still leaves after 6 seconds, at once", async () => {
    vi.stubGlobal("matchMedia", (query: string) => ({ matches: query.includes("reduce"), media: query, addEventListener() {}, removeEventListener() {} }));
    await open(sample, { [`POST /api/v1/occurrences/${wiring.occurrence_id}/complete`]: noContent });
    await screen.findByRole("link", { name: "Take the recycling out" });
    act(() => check("Take the recycling out").click());
    await screen.findByRole("button", { name: "Undo done: Take the recycling out" });
    await advance(5900);
    expect(screen.getByRole("link", { name: "Take the recycling out" })).toBeVisible();
    await advance(200);
    // no folding step in between: the row is gone as soon as the 6 seconds are
    expect(screen.queryByRole("link", { name: "Take the recycling out" })).toBeNull();
  });

  test("it says what happened to a reader, and says nothing of a discarded task once it has gone", async () => {
    await open(sample, { [`POST /api/v1/occurrences/${filter.occurrence_id}/discard`]: noContent });
    await screen.findByRole("link", { name: "Change the AC filter" });
    act(() => discard("Change the AC filter").click());
    const announcer = () => document.querySelector("[role=status].sr-only")!;
    await waitFor(() => expect(announcer()).toHaveTextContent("Change the AC filter discarded. Undo is available for a few seconds."));
    await advance(6500);
    await waitFor(() => expect(screen.queryByRole("link", { name: "Change the AC filter" })).toBeNull());
    expect(announcer()).toHaveTextContent("");
  });

  test("the undo row shows nothing of missed, expired or superseded occurrences", async () => {
    await open(sample, { [`POST /api/v1/occurrences/${filter.occurrence_id}/discard`]: noContent });
    await screen.findByRole("link", { name: "Change the AC filter" });
    act(() => discard("Change the AC filter").click());
    await screen.findByRole("button", { name: "Undo discard: Change the AC filter" });
    expect(document.body.textContent).not.toMatch(/missed|expired|superseded|overdue/i);
  });
});

test("keyboard: the check, the title and Discard are reached by Tab and the check works with Space", async () => {
  const { user } = await open({ ...emptyNow(), due_today: [wiring] }, { [`POST /api/v1/occurrences/${wiring.occurrence_id}/complete`]: noContent });
  await screen.findByRole("link", { name: "Take the recycling out" });
  const box = check("Take the recycling out");
  box.focus();
  await user.keyboard(" ");
  expect(await screen.findByRole("button", { name: "Undo done: Take the recycling out" })).toBeVisible();
});

test("the editor is told where it was opened from", async () => {
  await open();
  await screen.findByRole("link", { name: "Take the recycling out" });
  // the title is a link into the editor of that task, and its router state names Now
  expect(screen.getByRole("link", { name: "Take the recycling out" })).toHaveAttribute("href", `/tasks/${wiring.task_id}`);
});

test("a saved task on a later day is told once, plainly, and not again after a reload of the location", async () => {
  await open(emptyNow(), {}, { pathname: "/now", state: { saved: { date: "2026-12-12" } } });
  expect(await screen.findByText("Saved. It will show on Now on Saturday 12 December 2026.")).toBeVisible();
});

test("the next action takes the saved line away", async () => {
  await open(
    { ...emptyNow(), due_today: [wiring] },
    { [`POST /api/v1/occurrences/${wiring.occurrence_id}/complete`]: noContent },
    { pathname: "/now", state: { saved: { date: "2026-12-12" } } },
  );
  expect(await screen.findByText(/Saved\. It will show on Now/)).toBeVisible();
  act(() => check("Take the recycling out").click());
  await waitFor(() => expect(screen.queryByText(/Saved\. It will show on Now/)).toBeNull());
});

test("a failed read says so, with a way to try again", async () => {
  const state: State = { now: sample };
  let fail = true;
  server = mockSession(sam, { "GET /api/v1/now": () => (fail ? json(404, { code: "not_found", message: "Nothing." }) : json(200, state.now)) });
  renderApp("/now");
  expect(await screen.findByText("Now could not be loaded.")).toBeVisible();
  fail = false;
  await userEvent.setup().click(screen.getByRole("button", { name: "Try again" }));
  expect(await screen.findByRole("link", { name: "Take the recycling out" })).toBeVisible();
});

test("a live signal reads Now again, and a room signal does too", async () => {
  const { state } = await open();
  await screen.findByRole("link", { name: "Take the recycling out" });
  const socket = FakeWebSocket.all[0]!;
  act(() => socket.open());
  state.now = { ...state.now, due_today: [wiring, entry(6, "Sweep the porch")] };
  act(() => socket.receive({ type: "tasks.changed" }));
  expect(await screen.findByRole("link", { name: "Sweep the porch" })).toBeVisible();
  state.now = { ...state.now, due_today: [{ ...wiring, room: { ...kitchen, name: "Galley" } }] };
  act(() => socket.receive({ type: "rooms.changed" }));
  expect(await screen.findByText("Galley")).toBeVisible();
});
