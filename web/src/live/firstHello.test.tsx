/**
 * What changes between a screen's first read and the live connection being ready sends no message to this window, so
 * the first `hello` has to read what is open again, once.
 */
import { act, screen, waitFor } from "@testing-library/react";
import { FakeWebSocket } from "../test/fakeWebSocket";
import { json, mockSession, renderApp, sam, testHome, type Me } from "../test/server";
import { emptyNow, entry } from "../test/tasks";

let server: ReturnType<typeof mockSession>;
beforeEach(() => FakeWebSocket.all.splice(0));
afterEach(() => server.restore());

const count = (key: string) => server.requests.filter((request) => request === key).length;
const hello = { type: "hello", version: "dev" } as const;
const greet = () => {
  const socket = FakeWebSocket.all[0]!;
  act(() => socket.open());
  act(() => socket.receive(hello));
};
const pause = () => act(() => new Promise<void>((resolve) => setTimeout(resolve, 20)));

test("Now shows a task added in the gap, after one more read of what is open and no more", async () => {
  let now = emptyNow();
  server = mockSession(sam, { "GET /api/v1/now": () => json(200, now) });
  renderApp("/now");
  await screen.findByRole("heading", { level: 1 });
  await waitFor(() => expect(FakeWebSocket.all).toHaveLength(1));
  await pause();
  const reads = { now: count("GET /api/v1/now"), me: count("GET /api/v1/me") };
  now = { ...emptyNow(), due_today: [entry(1, "Added in the gap")] };
  greet();
  expect(await screen.findByText("Added in the gap")).toBeInTheDocument();
  await pause();
  expect(count("GET /api/v1/now")).toBe(reads.now + 1);
  expect(count("GET /api/v1/me")).toBe(reads.me + 1);
});

test("Things shows a place added in the gap", async () => {
  const places = [testHome];
  server = mockSession(sam, { "GET /api/v1/places": () => json(200, [...places]) });
  renderApp("/things");
  await screen.findByRole("link", { name: "Home" });
  await waitFor(() => expect(FakeWebSocket.all).toHaveLength(1));
  places.push({ id: "0198b000-0000-7000-8000-000000000001", name: "Kitchen", parent_id: testHome.id });
  greet();
  expect(await screen.findByRole("link", { name: "Kitchen" })).toBeInTheDocument();
});

test("a read still on its way at the first hello is asked again, as its answer may predate the change", async () => {
  let now = emptyNow();
  let release: () => void = () => undefined;
  let first = true;
  server = mockSession(sam, {
    "GET /api/v1/now": () => {
      const answer = now;
      if (!first) return json(200, answer);
      first = false;
      return new Promise<Response>((resolve) => (release = () => resolve(json(200, answer))));
    },
  });
  renderApp("/now");
  await waitFor(() => expect(count("GET /api/v1/now")).toBe(1));
  await waitFor(() => expect(FakeWebSocket.all).toHaveLength(1));
  now = { ...emptyNow(), due_today: [entry(1, "Added in the gap")] };
  greet();
  release();
  expect(await screen.findByText("Added in the gap")).toBeInTheDocument();
  expect(count("GET /api/v1/now")).toBe(2);
});

test("a change of the member made in the gap is shown", async () => {
  let me: Me = sam;
  server = mockSession(sam, { "GET /api/v1/me": () => json(200, me) });
  renderApp("/house");
  await screen.findByRole("heading", { level: 1, name: "House" });
  await waitFor(() => expect(FakeWebSocket.all).toHaveLength(1));
  me = { ...sam, version: 2, member: { ...sam.member, language: "fr", time_format: "h24" } };
  greet();
  await waitFor(() => expect(screen.queryByRole("heading", { level: 1, name: "House" })).toBeNull());
});

test("an answer that was a refusal is not asked for again by the first hello", async () => {
  const item = "0198b000-0000-7000-8000-000000000009";
  server = mockSession(sam, {
    [`GET /api/v1/items/${item}`]: () => json(404, { code: "item_not_found", message: "Server words." }),
  });
  renderApp(`/things/items/${item}`);
  await waitFor(() => expect(count(`GET /api/v1/items/${item}`)).toBe(1));
  await waitFor(() => expect(FakeWebSocket.all).toHaveLength(1));
  await pause();
  greet();
  await pause();
  expect(count(`GET /api/v1/items/${item}`)).toBe(1);
});
