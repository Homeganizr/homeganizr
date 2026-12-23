import { act, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { onlineManager } from "@tanstack/react-query";
import type { components } from "../../api/gen/schema";
import { countQuietMs, countTimeoutMs } from "../../items/counting";
import { sessionKeys, signOutWaitMs, watchSiblingTabs } from "../../session/queries";
import { FakeWebSocket } from "../../test/fakeWebSocket";
import { json, mockSession, notSignedIn, renderApp, sam, testHome } from "../../test/server";

type Item = components["schemas"]["Item"];

const id = (n: number) => `0198b000-0000-7000-8000-00000000000${n}`;
const garage = { id: id(2), name: "Garage", parent_id: testHome.id };
const bulbs: Item = { id: id(5), place_id: garage.id, name: "Bulbs", quantity: 2 };
const fuses: Item = { id: id(6), place_id: garage.id, name: "Fuses", quantity: 7 };

const list = `GET /api/v1/places/${garage.id}/items`;
const counts = `POST /api/v1/items/${bulbs.id}/quantity-changes`;
const fuseCounts = `POST /api/v1/items/${fuses.id}/quantity-changes`;
const error = (status: number, code: string) => json(status, { code, message: "Server words." });

let server: ReturnType<typeof mockSession>;
beforeEach(() => FakeWebSocket.all.splice(0));
afterEach(() => {
  vi.useRealTimers();
  Reflect.deleteProperty(document, "visibilityState");
  server.restore();
});

const count = (key: string) => server.requests.filter((request) => request === key).length;
const pause = (ms: number) => act(() => new Promise<void>((resolve) => setTimeout(resolve, ms)));
const sent = (key: string, bodies: unknown[]) =>
  waitFor(() => expect(server.bodies[key]).toEqual(bodies), { timeout: 2000 });
function held(answer: () => Response) {
  let release: () => void = () => undefined;
  const wait = new Promise<void>((resolve) => (release = resolve));
  return { release, handler: async () => (await wait, answer()) };
}

type Handlers = NonNullable<Parameters<typeof mockSession>[1]>;
async function open(extra: Handlers, path = `/things/${garage.id}`) {
  const state = { items: [bulbs, fuses] };
  server = mockSession(sam, {
    "GET /api/v1/places": () => json(200, [testHome, garage]),
    [list]: () => json(200, { items: state.items }),
    ...extra,
  });
  const user = userEvent.setup();
  const view = renderApp(path);
  await screen.findByRole("group", { name: "Quantity of Bulbs" });
  return { user, state, ...view };
}
const press = (name: string, times = 1) =>
  act(() => {
    for (let n = 0; n < times; n += 1) screen.getByRole("button", { name: `One more ${name}` }).click();
  });
const quantity = (name: string) =>
  within(screen.getByRole("group", { name: `Quantity of ${name}` })).getByText(/^\d+$/);
const socket = () => {
  const open = FakeWebSocket.all[0]!;
  act(() => open.open());
  return open;
};

test("two items are counted each with its own request, and one failure's note stays after the other succeeds", async () => {
  const slow = held(() => json(200, { ...fuses, quantity: 8 }));
  const refused = held(() => error(409, "quantity_out_of_range"));
  await open({ [counts]: refused.handler, [fuseCounts]: slow.handler });
  press("Bulbs");
  press("Fuses");
  await sent(counts, [{ delta: 1 }]);
  await sent(fuseCounts, [{ delta: 1 }]);
  act(() => refused.release());
  expect(await screen.findByText(/Bulbs was not counted/, undefined, { timeout: 2000 })).toBeVisible();
  act(() => slow.release());
  await waitFor(() => expect(count(list)).toBeGreaterThanOrEqual(3));
  expect(screen.getByText(/Bulbs was not counted/)).toBeVisible();
  expect(server.bodies[counts]).toEqual([{ delta: 1 }]);
  expect(server.bodies[fuseCounts]).toEqual([{ delta: 1 }]);
});

test("a network failure is said, the count is read again and nothing is resent", async () => {
  await open({ [counts]: () => Promise.reject(new TypeError("offline")) });
  press("Bulbs", 2);
  expect(await screen.findByText(/may not have been saved/, undefined, { timeout: 2000 })).toBeVisible();
  await waitFor(() => expect(quantity("Bulbs")).toHaveTextContent("2"));
  await pause(countQuietMs + 200);
  expect(server.bodies[counts]).toEqual([{ delta: 2 }]);
});

test("a failure drops the presses queued behind it", async () => {
  const slow = held(() => error(429, "too_many_requests"));
  await open({ [counts]: slow.handler });
  press("Bulbs");
  await sent(counts, [{ delta: 1 }]);
  press("Bulbs", 3);
  expect(quantity("Bulbs")).toHaveTextContent("6");
  act(() => slow.release());
  expect(await screen.findByText(/may not have been saved/)).toBeVisible();
  await waitFor(() => expect(quantity("Bulbs")).toHaveTextContent("2"));
  await pause(countQuietMs + 200);
  expect(server.bodies[counts]).toEqual([{ delta: 1 }]);
});

test("a request with no answer is given up, so later presses are not stuck behind it", async () => {
  await open({ [counts]: () => new Promise<Response>(() => undefined) });
  vi.useFakeTimers({ shouldAdvanceTime: true });
  press("Bulbs");
  await act(() => vi.advanceTimersByTimeAsync(countQuietMs));
  expect(count(counts)).toBe(1);
  press("Bulbs");
  await act(() => vi.advanceTimersByTimeAsync(countTimeoutMs));
  expect(await screen.findByText(/may not have been saved/)).toBeVisible();
  expect(quantity("Bulbs")).toHaveTextContent("2");
});

test("a hidden tab sends what is pending at once", async () => {
  await open({ [counts]: () => json(200, { ...bulbs, quantity: 3 }) });
  press("Bulbs");
  Object.defineProperty(document, "visibilityState", { configurable: true, get: () => "hidden" });
  act(() => void document.dispatchEvent(new Event("visibilitychange")));
  await waitFor(() => expect(server.bodies[counts]).toEqual([{ delta: 1 }]), { timeout: countQuietMs / 2 });
  await pause(countQuietMs + 200);
  expect(count(counts)).toBe(1);
});

test("a page going away sends the pending count at once", async () => {
  await open({ [counts]: () => json(200, { ...bulbs, quantity: 4 }) });
  press("Bulbs", 2);
  act(() => void window.dispatchEvent(new Event("pagehide")));
  await waitFor(() => expect(server.bodies[counts]).toEqual([{ delta: 2 }]), { timeout: countQuietMs / 2 });
});

test("a page going away sends the rest beside the request on its way, and says if it fails", async () => {
  const slow = held(() => json(200, { ...bulbs, quantity: 3 }));
  let requests = 0;
  await open({ [counts]: () => ((requests += 1) === 1 ? slow.handler() : error(429, "too_many_requests")) });
  press("Bulbs");
  await sent(counts, [{ delta: 1 }]);
  press("Bulbs", 2);
  act(() => void window.dispatchEvent(new Event("pagehide")));
  await waitFor(() => expect(server.bodies[counts]).toEqual([{ delta: 1 }, { delta: 2 }]), { timeout: 300 });
  expect(await screen.findByText(/may not have been saved/)).toBeVisible();
  act(() => slow.release());
  await pause(countQuietMs + 200);
  expect(count(counts)).toBe(2);
});

test("signing out inside the wait sends the count and waits for its answer before the session ends", async () => {
  const slow = held(() => json(200, { ...bulbs, quantity: 3 }));
  const { user } = await open({
    [counts]: slow.handler,
    "DELETE /api/v1/session": () => new Response(null, { status: 204 }),
  });
  press("Bulbs");
  await user.click(screen.getByRole("button", { name: "Sign out" }));
  await sent(counts, [{ delta: 1 }]);
  await pause(100);
  expect(count("DELETE /api/v1/session")).toBe(0);
  act(() => slow.release());
  await waitFor(() => expect(count("DELETE /api/v1/session")).toBe(1));
});

const signOut = () => screen.getAllByRole("button", { name: "Sign out" })[0]!;
const signedOut = "DELETE /api/v1/session";
const notSaved = "A count may not have been saved.";
const gone = () => new Response(null, { status: 204 });
const signInScreen = () => screen.findByRole("heading", { level: 1, name: "Welcome home" });

test("a slow count is waited for, and when all is saved sign-in says nothing", async () => {
  const slow = held(() => json(200, { ...bulbs, quantity: 3 }));
  await open({ [counts]: slow.handler, [signedOut]: gone });
  vi.useFakeTimers({ shouldAdvanceTime: true });
  press("Bulbs");
  act(() => signOut().click());
  await act(() => vi.advanceTimersByTimeAsync(signOutWaitMs - 500));
  expect(count(counts)).toBe(1);
  expect(count(signedOut)).toBe(0);
  expect(signOut()).toHaveAttribute("aria-disabled", "true");
  act(() => slow.release());
  await signInScreen();
  expect(count(signedOut)).toBe(1);
  expect(screen.queryByText(notSaved)).toBeNull();
});

test("a stalled count does not stop one press from signing out, and sign-in says so until the next sign-in", async () => {
  await open({
    [counts]: () => new Promise<Response>(() => undefined),
    [signedOut]: gone,
    "POST /api/v1/session": () => json(200, sam),
  });
  vi.useFakeTimers({ shouldAdvanceTime: true });
  const user = userEvent.setup({ advanceTimers: vi.advanceTimersByTime });
  press("Bulbs");
  act(() => signOut().click());
  await act(() => vi.advanceTimersByTimeAsync(signOutWaitMs));
  await signInScreen();
  expect(count(signedOut)).toBe(1);
  expect(await screen.findByText(notSaved)).toBeVisible();
  expect(screen.getByRole("status")).toHaveTextContent(notSaved);
  expect(screen.queryByText(/Bulbs/)).toBeNull();
  await user.type(screen.getByLabelText("Email"), "sam@example.com");
  await user.type(screen.getByLabelText("Password"), "correct horse battery{Enter}");
  await waitFor(() => expect(screen.queryByRole("heading", { name: "Welcome home" })).toBeNull());
  expect(screen.queryByText(notSaved)).toBeNull();
});

test("a refused count does not stop one press from signing out, and sign-in says so", async () => {
  await open({ [counts]: () => error(429, "too_many_requests"), [signedOut]: gone });
  press("Bulbs");
  act(() => signOut().click());
  await signInScreen();
  expect(count(signedOut)).toBe(1);
  expect(await screen.findByText(notSaved)).toBeVisible();
});

test("a count that failed after the member left, with no note seen, is said on sign-in", async () => {
  const { navigate } = await open({ [counts]: () => error(429, "too_many_requests"), [signedOut]: gone });
  press("Bulbs");
  act(() => navigate("/house"));
  await screen.findByRole("heading", { level: 1, name: "House" });
  await sent(counts, [{ delta: 1 }]);
  await pause(50);
  act(() => signOut().click());
  await signInScreen();
  expect(count(signedOut)).toBe(1);
  expect(await screen.findByText(notSaved)).toBeVisible();
});

test("a sign-out that fails says only that, and the member stays signed in", async () => {
  await open({ [counts]: () => error(429, "too_many_requests"), [signedOut]: () => error(503, "unavailable") });
  press("Bulbs");
  act(() => signOut().click());
  expect(await screen.findByText(/We couldn't sign you out/)).toBeVisible();
  expect(count(signedOut)).toBe(1);
  expect(screen.queryByText(notSaved)).toBeNull();
});

test("a window closed during the wait sends the sign-out at once, kept alive, and only once", async () => {
  let keptAlive: boolean | undefined;
  await open({
    [counts]: () => new Promise<Response>(() => undefined),
    [signedOut]: (request) => ((keptAlive = request.keepalive), gone()),
  });
  press("Bulbs");
  act(() => signOut().click());
  await sent(counts, [{ delta: 1 }]);
  act(() => void window.dispatchEvent(new Event("pagehide")));
  await waitFor(() => expect(count(signedOut)).toBe(1), { timeout: 500 });
  expect(keptAlive).toBe(true);
  await signInScreen();
  expect(count(signedOut)).toBe(1);
});

test("a session that ended during the wait sends no sign-out", async () => {
  let ended = false;
  await open({
    "GET /api/v1/me": () => (ended ? notSignedIn() : json(200, sam)),
    [counts]: () => new Promise<Response>(() => undefined),
  });
  const live = socket();
  vi.useFakeTimers({ shouldAdvanceTime: true });
  press("Bulbs");
  act(() => signOut().click());
  ended = true;
  act(() => live.receive({ type: "session.ended" }));
  await signInScreen();
  await act(() => vi.advanceTimersByTimeAsync(signOutWaitMs + countQuietMs));
  expect(count(signedOut)).toBe(0);
  expect(count(counts)).toBe(1);
  expect(await screen.findByText(notSaved)).toBeVisible();
});

test("a press behind a count on its way is sent at once when sign-out is pressed", async () => {
  const slow = held(() => json(200, { ...bulbs, quantity: 3 }));
  let requests = 0;
  await open({
    [counts]: () => ((requests += 1) === 1 ? slow.handler() : json(200, { ...bulbs, quantity: 4 })),
    [signedOut]: gone,
  });
  press("Bulbs");
  await sent(counts, [{ delta: 1 }]);
  press("Bulbs");
  act(() => signOut().click());
  await waitFor(() => expect(server.bodies[counts]).toEqual([{ delta: 1 }, { delta: 1 }]), { timeout: 300 });
  act(() => slow.release());
  await signInScreen();
  expect(screen.queryByText(notSaved)).toBeNull();
});

test("a press made while sign-out is waiting is counted before the session ends", async () => {
  const slow = held(() => json(200, { ...bulbs, quantity: 3 }));
  await open({ [counts]: slow.handler, [fuseCounts]: () => json(200, { ...fuses, quantity: 8 }), [signedOut]: gone });
  press("Bulbs");
  act(() => signOut().click());
  await sent(counts, [{ delta: 1 }]);
  press("Fuses");
  act(() => slow.release());
  await waitFor(() => expect(count(signedOut)).toBe(1), { timeout: 2000 });
  expect(server.requests.indexOf(fuseCounts)).toBeGreaterThan(-1);
  expect(server.requests.indexOf(fuseCounts)).toBeLessThan(server.requests.indexOf(signedOut));
});

test("two presses on Sign out while a count is on its way send one request", async () => {
  const slow = held(() => json(200, { ...bulbs, quantity: 3 }));
  await open({ [counts]: slow.handler, [signedOut]: gone });
  press("Bulbs");
  act(() => {
    signOut().click();
    signOut().click();
  });
  act(() => slow.release());
  await waitFor(() => expect(count(signedOut)).toBe(1));
  await pause(100);
  expect(count(signedOut)).toBe(1);
});

test("a window hidden on another screen sends what was still waiting behind a count", async () => {
  const slow = held(() => json(200, { ...bulbs, quantity: 3 }));
  let requests = 0;
  const { navigate } = await open({
    [counts]: () => ((requests += 1) === 1 ? slow.handler() : json(200, { ...bulbs, quantity: 4 })),
  });
  press("Bulbs");
  await sent(counts, [{ delta: 1 }]);
  press("Bulbs");
  act(() => navigate("/house"));
  await screen.findByRole("heading", { level: 1, name: "House" });
  act(() => void window.dispatchEvent(new Event("pagehide")));
  await waitFor(() => expect(server.bodies[counts]).toEqual([{ delta: 1 }, { delta: 1 }]), { timeout: 300 });
});

test("a session that ended within the wait sends nothing", async () => {
  let ended = false;
  await open({ "GET /api/v1/me": () => (ended ? notSignedIn() : json(200, sam)) });
  const live = socket();
  press("Bulbs");
  ended = true;
  act(() => live.receive({ type: "session.ended" }));
  await waitFor(() => expect(screen.queryByRole("group", { name: "Quantity of Bulbs" })).toBeNull());
  await pause(countQuietMs + 200);
  expect(count(counts)).toBe(0);
});

test("a live change after the answer shows what the server holds then", async () => {
  const { state } = await open({ [counts]: () => json(200, { ...bulbs, quantity: 3 }) });
  const live = socket();
  state.items = [{ ...bulbs, quantity: 3 }, fuses];
  press("Bulbs");
  await waitFor(() => expect(count(list)).toBeGreaterThanOrEqual(2), { timeout: 2000 });
  state.items = [{ ...bulbs, quantity: 9 }, fuses];
  act(() => live.receive({ type: "items.changed" }));
  await waitFor(() => expect(quantity("Bulbs")).toHaveTextContent("9"));
});

test("a queued count goes before a typed quantity is saved", async () => {
  const patch = `PATCH /api/v1/items/${bulbs.id}`;
  const slow = held(() => json(200, { ...bulbs, quantity: 3 }));
  let requests = 0;
  const { user, navigate } = await open({
    [counts]: () => ((requests += 1) === 1 ? slow.handler() : json(200, { ...bulbs, quantity: 4 })),
    [`GET /api/v1/items/${bulbs.id}`]: () => json(200, bulbs),
    [patch]: () => json(200, { ...bulbs, quantity: 10 }),
  });
  press("Bulbs");
  await sent(counts, [{ delta: 1 }]);
  press("Bulbs");
  act(() => navigate(`/things/items/${bulbs.id}`));
  const field = await screen.findByLabelText("Quantity");
  await user.clear(field);
  await user.type(field, "10{Enter}");
  expect(count(patch)).toBe(0);
  act(() => slow.release());
  await sent(patch, [{ quantity: 10 }]);
  expect(server.requests.filter((request) => request === counts || request === patch)).toEqual([counts, counts, patch]);
});

test("an answer to Save after the member left does not pull them back", async () => {
  const patch = `PATCH /api/v1/items/${bulbs.id}`;
  const slow = held(() => json(200, { ...bulbs, name: "Lamps" }));
  const { user, navigate, location } = await open({
    [`GET /api/v1/items/${bulbs.id}`]: () => json(200, bulbs),
    [patch]: slow.handler,
  });
  act(() => navigate(`/things/items/${bulbs.id}`));
  await user.type(await screen.findByLabelText("Name"), "!{Enter}");
  act(() => navigate("/now"));
  act(() => slow.release());
  await pause(100);
  expect(location()).toBe("/now");
});

test("a window hidden during the wait sends the sign-out at once", async () => {
  await open({ [counts]: () => new Promise<Response>(() => undefined), [signedOut]: gone });
  press("Bulbs");
  act(() => signOut().click());
  await sent(counts, [{ delta: 1 }]);
  Object.defineProperty(document, "visibilityState", { configurable: true, get: () => "hidden" });
  act(() => void document.dispatchEvent(new Event("visibilitychange")));
  await waitFor(() => expect(count(signedOut)).toBe(1), { timeout: 500 });
});

test("offline, sign-out fails into its note and the key is free again", async () => {
  await open({ [signedOut]: () => Promise.reject(new TypeError("offline")) });
  act(() => onlineManager.setOnline(false));
  try {
    act(() => signOut().click());
    expect(await screen.findByText(/We couldn't sign you out/)).toBeVisible();
    await waitFor(() => expect(signOut()).not.toHaveAttribute("aria-disabled"));
  } finally {
    act(() => onlineManager.setOnline(true));
  }
});

test("a note about a count is brought into view", async () => {
  const scrolled: Element[] = [];
  Element.prototype.scrollIntoView = function (this: Element) {
    scrolled.push(this);
  };
  try {
    await open({ [counts]: () => error(429, "too_many_requests") });
    press("Bulbs");
    const note = await screen.findByText(/may not have been saved/, undefined, { timeout: 2000 });
    await waitFor(() => expect(scrolled).toContain(note));
  } finally {
    Reflect.deleteProperty(Element.prototype, "scrollIntoView");
  }
});

test("a sign-in seen in another tab's answer drops the line about a count", async () => {
  const { client } = await open({ [counts]: () => error(429, "too_many_requests"), [signedOut]: gone });
  press("Bulbs");
  act(() => signOut().click());
  expect(await screen.findByText(notSaved)).toBeVisible();
  await act(() => client.refetchQueries({ queryKey: sessionKeys.me }));
  expect(client.getQueryData(sessionKeys.countNotSaved)).toBeUndefined();
});

const stalled = () => new Promise<Response>(() => undefined);
/** The requests of the counts, with whether each is kept alive and was aborted. */
function watched(seen: Request[]) {
  return (request: Request) => (seen.push(request), stalled());
}

test("counts are ordinary requests, and only what a closing page still holds is kept alive", async () => {
  const seen: Request[] = [];
  await open({ [counts]: watched(seen), [fuseCounts]: watched(seen) });
  press("Bulbs");
  await sent(counts, [{ delta: 1 }]);
  press("Fuses");
  act(() => void window.dispatchEvent(new Event("pagehide")));
  await waitFor(() => expect(seen.map((request) => request.keepalive)).toEqual([false, true]), { timeout: 300 });
});

test("the sign-out aborts the counts on their way before it is sent", async () => {
  const seen: Request[] = [];
  let abortedFirst: boolean | undefined;
  await open({
    [counts]: watched(seen),
    [signedOut]: () => ((abortedFirst = seen.every((request) => request.signal.aborted)), gone()),
  });
  press("Bulbs");
  await sent(counts, [{ delta: 1 }]);
  act(() => signOut().click());
  await pause(50);
  act(() => void window.dispatchEvent(new Event("pagehide")));
  await signInScreen();
  expect(abortedFirst).toBe(true);
  expect(await screen.findByText(notSaved)).toBeVisible();
});

test("another tab signing out aborts this tab's counts and has it send none", async () => {
  const seen: Request[] = [];
  const { client } = await open({ [counts]: watched(seen), [fuseCounts]: watched(seen) });
  const stop = watchSiblingTabs(client);
  const other = new BroadcastChannel("homeganizr-session-others");
  try {
    press("Bulbs");
    await sent(counts, [{ delta: 1 }]);
    press("Fuses");
    act(() => other.postMessage({ kind: "sign-out-sent", id: "other" }));
    await waitFor(() => expect(seen[0]!.signal.aborted).toBe(true));
    await pause(countQuietMs + 200);
    expect(count(fuseCounts)).toBe(0);
    expect(client.getQueryData(sessionKeys.countNotSaved)).toBe(true);
  } finally {
    other.close();
    stop();
  }
});
