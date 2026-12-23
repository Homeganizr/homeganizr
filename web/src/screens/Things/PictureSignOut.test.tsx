import { act, fireEvent, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { components } from "../../api/gen/schema";
import { countQuietMs } from "../../items/counting";
import { sessionKeys, signOutWaitMs } from "../../session/queries";
import { FakeWebSocket } from "../../test/fakeWebSocket";
import { json, mockSession, notSignedIn, renderApp, sam, testHome } from "../../test/server";

type Item = components["schemas"]["Item"];
type Place = components["schemas"]["Place"];

const id = (n: number) => `0198b000-0000-7000-8000-00000000000${n}`;
const garage: Place = { id: id(2), name: "Garage", parent_id: testHome.id };
const bulbs: Item = { id: id(5), place_id: garage.id, name: "Bulbs", quantity: 2 };
const saw: Item = { id: id(7), place_id: garage.id, name: "Saw" };
const stored = { id: "0198c000-0000-7000-8000-000000000001", width: 800, height: 600 };

const placePut = `PUT /api/v1/places/${garage.id}/picture`;
const sawPut = `PUT /api/v1/items/${saw.id}/picture`;
const addItem = "POST /api/v1/items";
const signedOut = "DELETE /api/v1/session";
const counts = `POST /api/v1/items/${bulbs.id}/quantity-changes`;
const pictureLost = "A picture may not have been saved.";
const countLost = "A count may not have been saved.";

const jpeg = () => new File(["jpeg bytes"], "shed.jpg", { type: "image/jpeg" });
const gone = () => new Response(null, { status: 204 });
const { createObjectURL, revokeObjectURL } = URL;
const revoke = vi.fn();

let server: ReturnType<typeof mockSession>;
beforeEach(() => {
  FakeWebSocket.all.splice(0);
  URL.createObjectURL = () => "blob:chosen";
  URL.revokeObjectURL = revoke;
});
afterEach(() => {
  vi.useRealTimers();
  Reflect.deleteProperty(document, "visibilityState");
  URL.createObjectURL = createObjectURL;
  URL.revokeObjectURL = revokeObjectURL;
  revoke.mockClear();
  server.restore();
});

const count = (key: string) => server.requests.filter((request) => request === key).length;

/** A request held until `release`; `signal` is the one it was sent with, so a test can see it given up. */
function held(answer: () => Response) {
  let release: () => void = () => undefined;
  const wait = new Promise<void>((resolve) => (release = resolve));
  const seen: { signal?: AbortSignal } = {};
  return {
    release: () => release(),
    seen,
    handler: async (request: Request) => ((seen.signal = request.signal), await wait, answer()),
  };
}

type Handlers = NonNullable<Parameters<typeof mockSession>[1]>;
function start(path: string, extra: Handlers) {
  server = mockSession(sam, {
    "GET /api/v1/places": () => json(200, [testHome, garage]),
    [`GET /api/v1/places/${garage.id}/items`]: () => json(200, { items: [bulbs] }),
    [`GET /api/v1/items/${saw.id}`]: () => json(200, saw),
    [signedOut]: gone,
    ...extra,
  });
  return renderApp(path);
}
const fileInput = () => document.querySelector<HTMLInputElement>('input[data-picture="file"]')!;
const signOut = () => screen.getAllByRole("button", { name: "Sign out" })[0]!;
const signInScreen = () => screen.findByRole("heading", { level: 1, name: "Welcome home" });

/** A place's screen with a picture on its way. */
async function uploading(extra: Handlers = {}) {
  const put = held(() => json(200, { ...garage, picture: stored }));
  const view = start(`/things/${garage.id}`, { [placePut]: put.handler, ...extra });
  await screen.findByRole("button", { name: "Add a picture" });
  act(() => void fireEvent.change(fileInput(), { target: { files: [jpeg()] } }));
  await waitFor(() => expect(count(placePut)).toBe(1));
  return { ...view, put };
}

/** A new item with a chosen picture, Save not pressed yet. */
async function newSaw(extra: Handlers) {
  const view = start(`/things/items/new?place=${garage.id}`, extra);
  const user = userEvent.setup();
  await user.type(await screen.findByRole("textbox", { name: "Name" }), "Saw");
  await user.upload(fileInput(), jpeg());
  return { ...view, user };
}
const save = () => act(() => screen.getByRole("button", { name: "Save" }).click());

const wait = (ms: number) => act(() => vi.advanceTimersByTimeAsync(ms));
const fakeClock = () => vi.useFakeTimers({ shouldAdvanceTime: true });

const hide = () => {
  Object.defineProperty(document, "visibilityState", { configurable: true, get: () => "hidden" });
  act(() => void document.dispatchEvent(new Event("visibilitychange")));
};
/** Whether leaving the page now would ask to be confirmed. */
const asksToLeave = () => !window.dispatchEvent(new Event("beforeunload", { cancelable: true }));

describe("a picture on its way at sign-out", () => {
  test("is waited for, and when it is saved sign-in says nothing", async () => {
    const { put } = await uploading();
    fakeClock();
    act(() => signOut().click());
    await wait(signOutWaitMs - 500);
    expect(count(signedOut)).toBe(0);
    act(() => put.release());
    await signInScreen();
    expect(count(signedOut)).toBe(1);
    expect(put.seen.signal!.aborted).toBe(false);
    expect(screen.queryByText(pictureLost)).toBeNull();
  });

  test("is given up after the wait, before the sign-out request, and sign-in says so", async () => {
    const logged = vi.spyOn(console, "error");
    let abortedAtSignOut: boolean | undefined;
    const { put, client } = await uploading({
      [signedOut]: () => ((abortedAtSignOut = put.seen.signal!.aborted), gone()),
    });
    fakeClock();
    act(() => signOut().click());
    await wait(signOutWaitMs - 100);
    expect(count(signedOut)).toBe(0);
    await wait(100);
    await signInScreen();
    expect(abortedAtSignOut).toBe(true);
    // Given up on purpose: not reported as a fault.
    expect(logged.mock.calls.flat()).not.toContain("[mutation error]");
    logged.mockRestore();
    expect(await screen.findByText(pictureLost)).toBeVisible();
    expect(screen.queryByText(countLost)).toBeNull();
    expect(document.body).not.toHaveTextContent(/Garage|shed\.jpg|Sam/);
    // Nothing of the household is left in the cache.
    const left = client
      .getQueryCache()
      .getAll()
      .map((query) => JSON.stringify(query.state.data) ?? "");
    expect(left.join()).not.toMatch(/Garage|Bulbs/);
  });

  test("that fails inside the wait is said on sign-in", async () => {
    const put = held(() => json(503, { code: "unavailable", message: "Server words." }));
    await uploading({ [placePut]: put.handler });
    act(() => signOut().click());
    act(() => put.release());
    await signInScreen();
    expect(await screen.findByText(pictureLost)).toBeVisible();
  });

  test("is given up at once when the window is hidden during the wait", async () => {
    const { put } = await uploading();
    act(() => signOut().click());
    await waitFor(() => expect(signOut()).toHaveAttribute("aria-disabled", "true"));
    hide();
    await waitFor(() => expect(count(signedOut)).toBe(1), { timeout: 500 });
    expect(put.seen.signal!.aborted).toBe(true);
    await signInScreen();
    expect(await screen.findByText(pictureLost)).toBeVisible();
  });

  test("and a count: each has its own line", async () => {
    await uploading({ [counts]: () => new Promise<Response>(() => undefined) });
    fakeClock();
    act(() => screen.getByRole("button", { name: "One more Bulbs" }).click());
    await wait(countQuietMs);
    act(() => signOut().click());
    await wait(signOutWaitMs);
    await signInScreen();
    expect(await screen.findByText(pictureLost)).toBeVisible();
    expect(screen.getByText(countLost)).toBeVisible();
  });

  test("chosen after the sign-out request is sent is not sent at all, and sign-in says so", async () => {
    const ending = held(gone);
    start(`/things/${garage.id}`, { [signedOut]: ending.handler });
    await screen.findByRole("button", { name: "Add a picture" });
    act(() => signOut().click());
    await waitFor(() => expect(count(signedOut)).toBe(1));
    act(() => void fireEvent.change(fileInput(), { target: { files: [jpeg()] } }));
    act(() => ending.release());
    await signInScreen();
    expect(count(placePut)).toBe(0);
    expect(await screen.findByText(pictureLost)).toBeVisible();
  });

  test("a sign-out that fails leaves the member signed in, told on the screen", async () => {
    const { client } = await uploading({
      [signedOut]: () => json(503, { code: "unavailable", message: "Server words." }),
    });
    fakeClock();
    act(() => signOut().click());
    await wait(signOutWaitMs);
    expect(await screen.findByText(/We couldn't sign you out/)).toBeVisible();
    expect(screen.getByText("The picture was not saved. Try again in a moment.")).toBeVisible();
    // Nothing is left for a later sign-in screen to say.
    expect(client.getQueryData(sessionKeys.pictureNotSaved)).toBeUndefined();
  });

  test("on an item's own screen is given up too, and sign-in says so", async () => {
    const put = held(() => json(200, { ...saw, picture: stored }));
    start(`/things/items/${saw.id}`, { [sawPut]: put.handler });
    await screen.findByRole("button", { name: "Add a picture" });
    act(() => void fireEvent.change(fileInput(), { target: { files: [jpeg()] } }));
    await waitFor(() => expect(count(sawPut)).toBe(1));
    fakeClock();
    act(() => signOut().click());
    await wait(signOutWaitMs);
    await signInScreen();
    expect(put.seen.signal!.aborted).toBe(true);
    expect(await screen.findByText(pictureLost)).toBeVisible();
  });
});

describe("a new item saved with a picture, then sign-out", () => {
  const added = () => json(201, saw);
  const picture = () => json(200, { ...saw, picture: stored });

  test("waits for the item and then the picture", async () => {
    const add = held(added);
    const put = held(picture);
    await newSaw({ [addItem]: add.handler, [sawPut]: put.handler });
    save();
    await waitFor(() => expect(count(addItem)).toBe(1));
    act(() => signOut().click());
    act(() => add.release());
    await waitFor(() => expect(count(sawPut)).toBe(1));
    expect(count(signedOut)).toBe(0);
    act(() => put.release());
    await signInScreen();
    expect(count(signedOut)).toBe(1);
    expect(screen.queryByText(pictureLost)).toBeNull();
  });

  test("a slow save: the picture is never sent, and sign-in says so", async () => {
    const add = held(added);
    await newSaw({ [addItem]: add.handler, [sawPut]: picture });
    save();
    await waitFor(() => expect(count(addItem)).toBe(1));
    fakeClock();
    act(() => signOut().click());
    await wait(signOutWaitMs);
    await signInScreen();
    act(() => add.release());
    await wait(100);
    expect(count(sawPut)).toBe(0);
    expect(await screen.findByText(pictureLost)).toBeVisible();
    expect(revoke).toHaveBeenCalledWith("blob:chosen");
    expect(document.body).not.toHaveTextContent(/Garage|Saw|shed\.jpg/);
  });

  test("a slow upload is given up, and sign-in says so", async () => {
    const put = held(picture);
    await newSaw({ [addItem]: added, [sawPut]: put.handler });
    save();
    await waitFor(() => expect(count(sawPut)).toBe(1));
    fakeClock();
    act(() => signOut().click());
    await wait(signOutWaitMs);
    await signInScreen();
    expect(put.seen.signal!.aborted).toBe(true);
    expect(await screen.findByText(pictureLost)).toBeVisible();
  });

  test("a save that fails inside the wait is said on sign-in", async () => {
    const add = held(() => json(503, { code: "unavailable", message: "Server words." }));
    await newSaw({ [addItem]: add.handler });
    save();
    await waitFor(() => expect(count(addItem)).toBe(1));
    act(() => signOut().click());
    act(() => add.release());
    await signInScreen();
    expect(await screen.findByText(pictureLost)).toBeVisible();
  });

  test("a picture chosen but never saved goes with the form, without a word", async () => {
    await newSaw({});
    expect(asksToLeave()).toBe(false);
    act(() => signOut().click());
    await signInScreen();
    await act(() => new Promise<void>((resolve) => setTimeout(resolve, 50)));
    expect(screen.queryByText(pictureLost)).toBeNull();
  });
});

describe("a session ended from elsewhere with a picture on its way", () => {
  const ended = () => {
    const socket = FakeWebSocket.all[0]!;
    act(() => socket.open());
    act(() => socket.receive({ type: "session.ended" }));
  };

  test("by the live message: given up, and said on sign-in", async () => {
    let signed = true;
    const { put } = await uploading({ "GET /api/v1/me": () => (signed ? json(200, sam) : notSignedIn()) });
    signed = false;
    ended();
    await signInScreen();
    expect(put.seen.signal!.aborted).toBe(true);
    expect(await screen.findByText(pictureLost)).toBeVisible();
  });

  test("by a request answered not signed in", async () => {
    const { put } = await uploading({ [counts]: notSignedIn });
    act(() => screen.getByRole("button", { name: "One more Bulbs" }).click());
    await signInScreen();
    expect(put.seen.signal!.aborted).toBe(true);
    expect(await screen.findByText(pictureLost)).toBeVisible();
  });

  test("by the upload itself answered not signed in", async () => {
    const put = held(notSignedIn);
    await uploading({ [placePut]: put.handler });
    act(() => put.release());
    await signInScreen();
    expect(await screen.findByText(pictureLost)).toBeVisible();
  });

  test("with a new item still being saved: the picture is never sent", async () => {
    let signed = true;
    const add = held(() => json(201, saw));
    await newSaw({ "GET /api/v1/me": () => (signed ? json(200, sam) : notSignedIn()), [addItem]: add.handler });
    save();
    await waitFor(() => expect(count(addItem)).toBe(1));
    signed = false;
    ended();
    await signInScreen();
    act(() => add.release());
    await act(() => new Promise<void>((resolve) => setTimeout(resolve, 50)));
    expect(count(sawPut)).toBe(0);
    expect(await screen.findByText(pictureLost)).toBeVisible();
  });

  test("because another member took over: given up, and they are told nothing", async () => {
    let member = sam;
    const { put, client } = await uploading({ "GET /api/v1/me": () => json(200, member) });
    member = { ...sam, member: { ...sam.member, id: "0198a000-0000-7000-8000-000000000009", name: "Alex" } };
    await act(() => client.refetchQueries({ queryKey: sessionKeys.me }));
    await waitFor(() => expect(put.seen.signal!.aborted).toBe(true));
    expect(screen.queryByText(pictureLost)).toBeNull();
    expect(screen.queryByText(/was not saved/)).toBeNull();
    expect(asksToLeave()).toBe(false);
  });

  test("because another member took over, by the live message: given up, and sign-in says nothing", async () => {
    let member = sam;
    const { put } = await uploading({ "GET /api/v1/me": () => json(200, member) });
    member = { ...sam, member: { ...sam.member, id: "0198a000-0000-7000-8000-000000000009", name: "Alex" } };
    ended();
    await signInScreen();
    expect(put.seen.signal!.aborted).toBe(true);
    await act(() => new Promise<void>((resolve) => setTimeout(resolve, 50)));
    expect(screen.queryByText(pictureLost)).toBeNull();
    expect(screen.queryByText(countLost)).toBeNull();
  });

  test("sign out everywhere else keeps this browser's upload", async () => {
    const { put, navigate } = await uploading({
      "GET /api/v1/devices": () => json(200, []),
      "POST /api/v1/devices/sign-out-others": gone,
    });
    act(() => navigate("/house"));
    const user = userEvent.setup();
    await user.click(await screen.findByRole("button", { name: "Sign out everywhere else" }));
    await user.click(
      within(await screen.findByRole("dialog")).getByRole("button", { name: "Sign out everywhere else" }),
    );
    await waitFor(() => expect(count("POST /api/v1/devices/sign-out-others")).toBe(1));
    ended();
    await waitFor(() => expect(FakeWebSocket.all).toHaveLength(2));
    expect(put.seen.signal!.aborted).toBe(false);
    expect(screen.queryByText(pictureLost)).toBeNull();
    act(() => put.release());
    await waitFor(() => expect(asksToLeave()).toBe(false));
  });
});

describe("leaving the page", () => {
  test("is asked about only while a picture is on its way", async () => {
    const put = held(() => json(200, { ...garage, picture: stored }));
    start(`/things/${garage.id}`, { [placePut]: put.handler });
    await screen.findByRole("button", { name: "Add a picture" });
    expect(asksToLeave()).toBe(false);
    act(() => void fireEvent.change(fileInput(), { target: { files: [jpeg()] } }));
    expect(asksToLeave()).toBe(true);
    act(() => put.release());
    await waitFor(() => expect(asksToLeave()).toBe(false));
  });

  test("is asked about from the Save of a new item with a picture to the end of its upload", async () => {
    const add = held(() => json(201, saw));
    const put = held(() => json(200, { ...saw, picture: stored }));
    await newSaw({ [addItem]: add.handler, [sawPut]: put.handler });
    expect(asksToLeave()).toBe(false);
    save();
    expect(asksToLeave()).toBe(true);
    act(() => add.release());
    await waitFor(() => expect(count(sawPut)).toBe(1));
    expect(asksToLeave()).toBe(true);
    act(() => put.release());
    await waitFor(() => expect(asksToLeave()).toBe(false));
  });
});
