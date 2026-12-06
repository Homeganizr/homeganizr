import { act, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { vi } from "vitest";
import { currentLanguage } from "../i18n";
import { reportError } from "../lib/report-error";
import { reloadPage } from "../lib/reload";
import { FakeWebSocket } from "../test/fakeWebSocket";
import { json, mockSession, notSignedIn, renderApp, sam, type Me } from "../test/server";
import { QueryClient } from "@tanstack/react-query";
import { liveUrl, maxDelay, openLiveConnection, retryDelay, stableAfter } from "./connection";
import { isNewVersion, releaseOf } from "./version";

vi.mock("../lib/report-error", async (original) => ({ ...(await original<typeof import("../lib/report-error")>()), reportError: vi.fn() }));
vi.mock("../lib/reload", () => ({ reloadPage: vi.fn() }));

let server: ReturnType<typeof mockSession>;
afterEach(() => {
  vi.useRealTimers();
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
  server.restore();
  window.localStorage.removeItem("homeganizr.pending-language");
  vi.mocked(reportError).mockClear();
  vi.mocked(reloadPage).mockClear();
});

const spanishSam: Me = { ...sam, member: { ...sam.member, language: "es" } };
const meRequests = () => server.requests.filter((key) => key === "GET /api/v1/me").length;
const lastSocket = () => FakeWebSocket.all[FakeWebSocket.all.length - 1]!;

/** Signed-in app on House, its live socket open. */
async function openApp(extra: Parameters<typeof mockSession>[1] = {}) {
  server = mockSession(sam, extra);
  const view = renderApp("/house");
  await screen.findByRole("heading", { level: 1, name: "House" });
  await waitFor(() => expect(FakeWebSocket.all).toHaveLength(1));
  const socket = lastSocket();
  act(() => socket.open());
  return { socket, ...view };
}

test("it opens one connection to the live endpoint on this origin, and only while a member is signed in", async () => {
  server = mockSession(null);
  renderApp("/house");
  await screen.findByRole("heading", { level: 1, name: "Welcome home" });
  expect(FakeWebSocket.all).toHaveLength(0);
});

test("the address is the page's own origin, with ws or wss", () => {
  expect(liveUrl({ protocol: "http:", host: "localhost:5173" })).toBe("ws://localhost:5173/api/v1/live");
  expect(liveUrl({ protocol: "https:", host: "home.example" })).toBe("wss://home.example/api/v1/live");
});

test("signing out closes the connection and none is opened again", async () => {
  const user = userEvent.setup();
  server = mockSession(sam, { "DELETE /api/v1/session": () => new Response(null, { status: 204 }) });
  renderApp("/house");
  await screen.findByRole("heading", { level: 1, name: "House" });
  await waitFor(() => expect(FakeWebSocket.all).toHaveLength(1));
  act(() => FakeWebSocket.all[0]!.open());
  await user.click(screen.getAllByRole("button", { name: "Sign out" })[0]!);
  await screen.findByRole("heading", { level: 1, name: "Welcome home" });
  expect(FakeWebSocket.all[0]!.closedByApp).toBe(true);
  expect(FakeWebSocket.all).toHaveLength(1);
});

test("me.updated replaces the member, and the language follows without a reload", async () => {
  const { socket } = await openApp();
  expect(currentLanguage()).toBe("en");
  act(() => socket.receive({ type: "me.updated", me: spanishSam }));
  await waitFor(() => expect(currentLanguage()).toBe("es"));
  expect(screen.getByRole("heading", { level: 1 })).not.toHaveTextContent("House");
});

test("a choice of this device that the server has not confirmed wins over a message that says otherwise", async () => {
  const user = userEvent.setup();
  let confirm!: () => void;
  const { socket } = await openApp({
    "PATCH /api/v1/me": () => new Promise<Response>((resolve) => (confirm = () => resolve(json(200, spanishSam)))),
  });
  await user.click(screen.getByRole("radio", { name: "Español" }));
  await waitFor(() => expect(currentLanguage()).toBe("es"));
  act(() => socket.receive({ type: "me.updated", me: sam })); // another device's older state
  await act(async () => {});
  expect(currentLanguage()).toBe("es");
  confirm();
  await waitFor(() => expect(window.localStorage.getItem("homeganizr.pending-language")).toBeNull());
  expect(currentLanguage()).toBe("es");
  expect(server.requests.filter((key) => key === "PATCH /api/v1/me")).toHaveLength(1);
});

test("the message this device's own change causes changes nothing: one save, no flicker", async () => {
  const user = userEvent.setup();
  const { socket } = await openApp({ "PATCH /api/v1/me": () => json(200, spanishSam) });
  await user.click(screen.getByRole("radio", { name: "Español" }));
  act(() => socket.receive({ type: "me.updated", me: spanishSam }));
  await act(async () => {});
  expect(currentLanguage()).toBe("es");
  expect(server.requests.filter((key) => key === "PATCH /api/v1/me")).toHaveLength(1);
});

test("session.ended shows sign-in at once and the connection does not come back", async () => {
  vi.useFakeTimers({ shouldAdvanceTime: true });
  const { socket } = await openApp();
  act(() => socket.receive({ type: "session.ended" }));
  expect(await screen.findByRole("heading", { level: 1, name: "Welcome home" })).toBeInTheDocument();
  await act(() => vi.advanceTimersByTimeAsync(5 * maxDelay));
  expect(FakeWebSocket.all).toHaveLength(1);
  expect(socket.closedByApp).toBe(true);
});

test("after a drop it reconnects with a growing delay, and refetches every query once it is back", async () => {
  vi.useFakeTimers({ shouldAdvanceTime: true });
  vi.spyOn(Math, "random").mockReturnValue(1); // each wait is the whole of its step
  const { socket, client } = await openApp();
  const refetchAll = vi.spyOn(client, "invalidateQueries");
  const before = meRequests();
  act(() => socket.drop());
  await act(() => vi.advanceTimersByTimeAsync(999));
  expect(FakeWebSocket.all).toHaveLength(1);
  await act(() => vi.advanceTimersByTimeAsync(1));
  expect(FakeWebSocket.all).toHaveLength(2);
  expect(refetchAll).not.toHaveBeenCalled(); // not before it is back
  act(() => lastSocket().open());
  expect(refetchAll).toHaveBeenCalledTimes(1);
  await waitFor(() => expect(meRequests()).toBeGreaterThan(before));
});

test("a server that accepts and closes at once gets growing waits and a bounded number of refetches, until a connection proves itself", async () => {
  vi.useFakeTimers({ shouldAdvanceTime: true });
  vi.spyOn(Math, "random").mockReturnValue(1);
  const { socket, client } = await openApp();
  const invalidate = vi.spyOn(client, "invalidateQueries");
  act(() => socket.drop());
  const waits: number[] = [];
  for (let i = 0; i < 6; i++) {
    const made = FakeWebSocket.all.length;
    let waited = 0;
    while (FakeWebSocket.all.length === made && waited < 2 * maxDelay) {
      await act(() => vi.advanceTimersByTimeAsync(250));
      waited += 250;
    }
    waits.push(waited);
    act(() => lastSocket().open());
    act(() => lastSocket().receive({ type: "hello", version: "dev" }));
    await act(() => vi.advanceTimersByTimeAsync(50));
    act(() => lastSocket().drop());
  }
  expect(waits).toEqual([1000, 2000, 4000, 8000, 16000, 30000]);
  expect(invalidate.mock.calls.length).toBeLessThanOrEqual(3);
  // 61s passed in all: at most one refetch per 30s. One that stays open after hello proves itself: it is refetched, and the next drop starts over at 1s.
  const made = FakeWebSocket.all.length;
  await act(() => vi.advanceTimersByTimeAsync(30000));
  act(() => lastSocket().open());
  act(() => lastSocket().receive({ type: "hello", version: "dev" }));
  await act(() => vi.advanceTimersByTimeAsync(stableAfter));
  expect(invalidate).toHaveBeenCalled();
  const after = FakeWebSocket.all.length;
  expect(after).toBe(made + 1);
  act(() => lastSocket().drop());
  await act(() => vi.advanceTimersByTimeAsync(1000));
  expect(FakeWebSocket.all).toHaveLength(after + 1);
});

test("failed tries wait longer each time, up to a cap, and each failure asks who is signed in", async () => {
  vi.useFakeTimers({ shouldAdvanceTime: true });
  vi.spyOn(Math, "random").mockReturnValue(1);
  const { socket } = await openApp();
  act(() => socket.drop());
  const waits: number[] = [];
  for (let i = 0; i < 7; i++) {
    const made = FakeWebSocket.all.length;
    const meBefore = meRequests();
    let waited = 0;
    while (FakeWebSocket.all.length === made && waited < 2 * maxDelay) {
      await act(() => vi.advanceTimersByTimeAsync(250));
      waited += 250;
    }
    waits.push(waited);
    act(() => lastSocket().refuse());
    await waitFor(() => expect(meRequests()).toBe(meBefore + 1));
  }
  expect(waits).toEqual([1000, 2000, 4000, 8000, 16000, 30000, 30000]);
});

test("a try that fails and finds the session gone shows sign-in and stops trying", async () => {
  vi.useFakeTimers({ shouldAdvanceTime: true });
  let signedIn = true;
  const { socket } = await openApp();
  server.restore();
  server = mockSession(null, { "GET /api/v1/me": () => (signedIn ? json(200, sam) : notSignedIn()) });
  signedIn = false;
  act(() => socket.drop());
  await act(() => vi.advanceTimersByTimeAsync(2000));
  act(() => lastSocket().refuse());
  expect(await screen.findByRole("heading", { level: 1, name: "Welcome home" })).toBeInTheDocument();
  const made = FakeWebSocket.all.length;
  await act(() => vi.advanceTimersByTimeAsync(5 * maxDelay));
  expect(FakeWebSocket.all).toHaveLength(made);
});

test.each([
  ["a message that is not in the contract", { type: "me.updated", me: { member: 1 } }],
  ["a type this build does not know", { type: "household.renamed", name: "x" }],
  ["something that is not JSON", "not json {"],
])("%s is ignored and reported, and never reaches the screen", async (_name, message) => {
  const { socket } = await openApp();
  act(() => socket.receive(message));
  await act(async () => {});
  expect(reportError).toHaveBeenCalledTimes(1);
  expect(vi.mocked(reportError).mock.calls[0]![1]).toBe("live message");
  expect(currentLanguage()).toBe("en");
  expect(screen.getByRole("heading", { level: 1, name: "House" })).toBeInTheDocument();
});

describe("the new version note", () => {
  async function helloWith(own: string, server: string) {
    vi.stubGlobal("__APP_VERSION__", own);
    const { socket } = await openApp();
    act(() => socket.receive({ type: "hello", version: server }));
    await act(async () => {});
  }

  test("is shown, politely and with a Refresh key, when both are releases and they differ", async () => {
    await helloWith("v1.0.0", "v1.1.0");
    expect(await screen.findByText("A new version is ready.")).toBeInTheDocument();
    expect(screen.getByText("A new version is ready.").closest("[role=status]")).not.toBeNull();
    expect(screen.getByRole("button", { name: "Refresh" })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /dismiss|close/i })).toBeNull();
  });

  test.each([
    ["the same release", "v1.0.0", "v1.0.0"],
    ["a development build", "dev", "v1.1.0"],
    ["a build between releases", "v1.0.0-3-gabc123", "v1.1.0"],
    ["a server without a release", "v1.0.0", "dev"],
    ["a dirty server build", "v1.0.0", "v1.1.0-dirty"],
  ])("is not shown for %s", async (_name, own, theirs) => {
    await helloWith(own, theirs);
    expect(screen.queryByText("A new version is ready.")).toBeNull();
  });

  test("pressing Refresh twice reloads once", async () => {
    const user = userEvent.setup();
    await helloWith("v1.0.0", "v1.1.0");
    const key = await screen.findByRole("button", { name: "Refresh" });
    await user.dblClick(key);
    await user.click(key);
    expect(reloadPage).toHaveBeenCalledTimes(1);
  });

  test("it goes away on its own only by a reload: a new hello with the same version keeps it", async () => {
    await helloWith("v1.0.0", "v1.1.0");
    act(() => lastSocket().receive({ type: "hello", version: "v1.1.0" }));
    expect(screen.getByText("A new version is ready.")).toBeInTheDocument();
  });
});

test("the note, once shown, stays until a reload, whatever a later hello says", async () => {
  vi.stubGlobal("__APP_VERSION__", "v1.0.0");
  const { socket } = await openApp();
  act(() => socket.receive({ type: "hello", version: "v1.1.0" }));
  expect(await screen.findByText("A new version is ready.")).toBeInTheDocument();
  act(() => socket.receive({ type: "hello", version: "v1.0.0" })); // the server rolled back
  act(() => socket.receive({ type: "hello", version: "dev" }));
  expect(screen.getByText("A new version is ready.")).toBeInTheDocument();
  act(() => socket.drop());
  expect(screen.getByText("A new version is ready.")).toBeInTheDocument();
});

test("version rules", () => {
  expect(releaseOf("v0.1.0")).toBe("0.1.0");
  expect(releaseOf("0.1.0")).toBe("0.1.0");
  expect(releaseOf("dev")).toBeNull();
  expect(releaseOf("v0.1.0-2-gabc")).toBeNull();
  expect(isNewVersion("0.2.0", "v0.1.0")).toBe(true);
  expect(isNewVersion("v0.1.0", "0.1.0")).toBe(false);
  expect(isNewVersion(null, "v0.1.0")).toBe(false);
});

test("the wait grows, is jittered and is capped", () => {
  expect(retryDelay(0, () => 0)).toBe(500);
  expect(retryDelay(0, () => 1)).toBe(1000);
  expect(retryDelay(3, () => 1)).toBe(8000);
  expect(retryDelay(40, () => 1)).toBe(maxDelay);
  expect(retryDelay(40, () => 0)).toBe(maxDelay / 2);
});

describe("a socket stopped while it is still connecting", () => {
  const client = () => new QueryClient();

  test("is closed the instant it opens, delivers nothing, starts nothing, and no second socket exists meanwhile", () => {
    const queryClient = client();
    const invalidate = vi.spyOn(queryClient, "invalidateQueries");
    const refetch = vi.spyOn(queryClient, "refetchQueries");
    const first = openLiveConnection(queryClient, "ws://x/live");
    const old = lastSocket();
    first.close(); // the effect's cleanup, with the handshake still going
    expect(old.closedByApp).toBe(false); // the browser would complain about closing it now
    const second = openLiveConnection(queryClient, "ws://x/live"); // the remount
    expect(FakeWebSocket.all).toHaveLength(1); // it waits for the old attempt to end
    old.receive({ type: "session.ended" }); // nothing may be delivered
    act(() => old.open());
    expect(old.closedByApp).toBe(true);
    return Promise.resolve().then(async () => {
      await vi.waitFor(() => expect(FakeWebSocket.all).toHaveLength(2));
      expect(FakeWebSocket.live).toEqual([lastSocket()]);
      expect(invalidate).not.toHaveBeenCalled();
      expect(refetch).not.toHaveBeenCalled();
      second.close();
    });
  });

  test("that fails to open triggers no reconnect and no refetch, and does not hold the next one back", async () => {
    const queryClient = client();
    const refetch = vi.spyOn(queryClient, "refetchQueries");
    openLiveConnection(queryClient, "ws://x/live").close();
    const old = lastSocket();
    const next = openLiveConnection(queryClient, "ws://x/live");
    act(() => old.refuse());
    await vi.waitFor(() => expect(FakeWebSocket.all).toHaveLength(2));
    expect(refetch).not.toHaveBeenCalled();
    next.close();
  });

  test("a connection stopped while waiting for the old one never opens a socket", async () => {
    const queryClient = client();
    openLiveConnection(queryClient, "ws://x/live").close();
    const old = lastSocket();
    openLiveConnection(queryClient, "ws://x/live").close();
    act(() => old.open());
    await act(async () => {});
    expect(FakeWebSocket.all).toHaveLength(1);
  });

  test("signing out during a slow handshake, then signing in, never leaves two live sockets", async () => {
    const user = userEvent.setup();
    server = mockSession(sam, {
      "DELETE /api/v1/session": () => new Response(null, { status: 204 }),
      "POST /api/v1/session": () => json(200, sam),
    });
    renderApp("/house");
    await screen.findByRole("heading", { level: 1, name: "House" });
    await waitFor(() => expect(FakeWebSocket.all).toHaveLength(1));
    const slow = lastSocket(); // still connecting
    await user.click(screen.getAllByRole("button", { name: "Sign out" })[0]!);
    await screen.findByRole("heading", { level: 1, name: "Welcome home" });
    await user.type(screen.getByLabelText("Email"), "sam@example.com");
    await user.type(screen.getByLabelText("Password"), "correct horse");
    await user.click(screen.getByRole("button", { name: "Sign in" }));
    await screen.findByRole("heading", { level: 1, name: "Now" });
    expect(FakeWebSocket.all).toHaveLength(1);
    act(() => slow.open());
    await waitFor(() => expect(FakeWebSocket.all).toHaveLength(2));
    expect(slow.closedByApp).toBe(true);
    expect(FakeWebSocket.live).toEqual([lastSocket()]);
  });
});

test("the first try that opens after a refused one still catches up", async () => {
  vi.useFakeTimers({ shouldAdvanceTime: true });
  server = mockSession(sam);
  const { client } = renderApp("/house");
  await screen.findByRole("heading", { level: 1, name: "House" });
  await waitFor(() => expect(FakeWebSocket.all).toHaveLength(1));
  const invalidate = vi.spyOn(client, "invalidateQueries");
  act(() => lastSocket().refuse()); // the handshake was refused: this socket never opened
  await act(() => vi.advanceTimersByTimeAsync(2000));
  expect(FakeWebSocket.all).toHaveLength(2);
  act(() => lastSocket().open());
  expect(invalidate).toHaveBeenCalledTimes(1);
});

describe("the order in which the language reaches the screen", () => {
  const frenchSam: Me = { ...sam, member: { ...sam.member, language: "fr" } };
  const patches = () => server.requests.filter((key) => key === "PATCH /api/v1/me").length;

  /** `GET /me` answers at once, until `hold()` says the next answer waits for `release()`. */
  function slowMe(answer: Me) {
    let held = false;
    let release: () => void = () => undefined;
    return {
      hold: () => (held = true),
      release: () => release(),
      handler: () =>
        held
          ? new Promise<Response>((resolve) => (release = () => resolve(json(200, answer))))
          : json(200, sam),
    };
  }

  test("a reconnect's older answer does not undo a newer live message", async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    const me = slowMe(sam);
    const { socket } = await openApp({ "GET /api/v1/me": me.handler });
    act(() => socket.drop());
    await act(() => vi.advanceTimersByTimeAsync(2000));
    me.hold();
    const before = meRequests();
    act(() => lastSocket().open()); // everything is asked again; the answer for me is held
    await waitFor(() => expect(meRequests()).toBeGreaterThan(before));
    act(() => lastSocket().receive({ type: "me.updated", me: spanishSam }));
    await waitFor(() => expect(currentLanguage()).toBe("es"));
    me.release(); // the older, English answer comes late
    await act(async () => {});
    await act(() => vi.advanceTimersByTimeAsync(100));
    expect(currentLanguage()).toBe("es");
  });

  test("a choice of this device stays in force when a reconnect's answer still says the old language", async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    const user = userEvent.setup({ advanceTimers: vi.advanceTimersByTime });
    const { socket, client } = await openApp({ "PATCH /api/v1/me": () => new Promise<Response>(() => undefined) });
    await user.click(screen.getByRole("radio", { name: "Español" }));
    await waitFor(() => expect(currentLanguage()).toBe("es"));
    act(() => socket.drop());
    await act(() => vi.advanceTimersByTimeAsync(2000));
    const before = meRequests();
    act(() => lastSocket().open()); // the account still says English, as the save has not been answered
    await waitFor(() => expect(meRequests()).toBeGreaterThan(before));
    await act(() => vi.advanceTimersByTimeAsync(100));
    expect(currentLanguage()).toBe("es");
    expect(client.getQueryData<Me>(["session", "any", "me"])?.member.language).toBe("es");
  });

  test("a confirmation by live message ends the pending choice even if the save's answer is lost", async () => {
    const user = userEvent.setup();
    const error = vi.spyOn(console, "error").mockImplementation(() => undefined);
    let lose: () => void = () => undefined;
    const { socket } = await openApp({
      "PATCH /api/v1/me": () => new Promise<Response>((_resolve, reject) => (lose = () => reject(new TypeError("Failed to fetch")))),
    });
    await user.click(screen.getByRole("radio", { name: "Español" }));
    await waitFor(() => expect(currentLanguage()).toBe("es"));
    act(() => socket.receive({ type: "me.updated", me: spanishSam })); // the server's echo
    expect(window.localStorage.getItem("homeganizr.pending-language")).toBeNull();
    lose(); // the answer never arrives
    await act(async () => {});
    act(() => socket.receive({ type: "me.updated", me: frenchSam })); // another device
    await waitFor(() => expect(currentLanguage()).toBe("fr"));
    expect(patches()).toBe(1);
    error.mockRestore();
  });

  test("a save's answer that comes after a newer live message does not undo it", async () => {
    const user = userEvent.setup();
    let confirm!: () => void;
    const { socket } = await openApp({
      "PATCH /api/v1/me": () => new Promise<Response>((resolve) => (confirm = () => resolve(json(200, spanishSam)))),
    });
    await user.click(screen.getByRole("radio", { name: "Español" }));
    act(() => socket.receive({ type: "me.updated", me: spanishSam }));
    act(() => socket.receive({ type: "me.updated", me: frenchSam }));
    await waitFor(() => expect(currentLanguage()).toBe("fr"));
    confirm();
    await act(async () => {});
    await act(async () => {});
    expect(currentLanguage()).toBe("fr");
  });
});
