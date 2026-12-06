import { act, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { vi } from "vitest";
import { currentLanguage } from "../i18n";
import { reportError } from "../lib/report-error";
import { reloadPage } from "../lib/reload";
import { FakeWebSocket } from "../test/fakeWebSocket";
import { json, mockSession, notSignedIn, renderApp, sam, type Me } from "../test/server";
import { liveUrl, maxDelay, retryDelay } from "./connection";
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
