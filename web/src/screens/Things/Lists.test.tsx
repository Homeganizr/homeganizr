import { act, fireEvent, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { components } from "../../api/gen/schema";
import { countQuietMs } from "../../items/counting";
import { FakeWebSocket } from "../../test/fakeWebSocket";
import { json, mockSession, renderApp, sam, testHome } from "../../test/server";

type LocatedItem = components["schemas"]["LocatedItem"];

const id = (n: number) => `0198b000-0000-7000-8000-00000000000${n}`;
const garage = { id: id(2), name: "Garage", parent_id: testHome.id };
const path = [
  { id: testHome.id, name: "Home" },
  { id: garage.id, name: "Garage" },
];
const item = (n: number, name: string, more: Partial<LocatedItem>): LocatedItem => ({
  id: id(n),
  place_id: garage.id,
  name,
  path,
  ...more,
});
const bulbs = item(5, "Bulbs", { quantity: 2, minimum: 3 });
const fuses = item(6, "Fuses", { quantity: 1, minimum: 5 });
const milk = item(7, "Milk", { expires_on: "2027-02-27", quantity: 1 });
const eggs = item(8, "Eggs", { expires_on: "2027-03-01" });

const counts = `POST /api/v1/items/${bulbs.id}/quantity-changes`;

let server: ReturnType<typeof mockSession>;
beforeEach(() => FakeWebSocket.all.splice(0));
afterEach(() => {
  vi.useRealTimers();
  server.restore();
});

type Handlers = NonNullable<Parameters<typeof mockSession>[1]>;
function open(at: string, extra: Handlers = {}) {
  const state = { low: [bulbs, fuses], expiring: [milk, eggs], more: false };
  server = mockSession(sam, {
    "GET /api/v1/places": () => json(200, [testHome, garage]),
    "GET /api/v1/low-items": () => json(200, { items: state.low, more: state.more }),
    "GET /api/v1/expiring-items": () => json(200, { today: "2027-03-01", items: state.expiring, more: state.more }),
    ...extra,
  });
  const user = userEvent.setup();
  return { user, state, ...renderApp(at) };
}
const socket = () => {
  const first = FakeWebSocket.all[0]!;
  act(() => first.open());
  return first;
};
const row = (name: string) => screen.getByRole("link", { name }).closest("li")!;

test("Things has a key to each list", async () => {
  open("/things", { [`GET /api/v1/places/${testHome.id}/items`]: () => json(200, { items: [] }) });
  const lists = await screen.findByRole("navigation", { name: "Lists" });
  expect(within(lists).getByRole("link", { name: "Expiring soon" })).toHaveAttribute("href", "/things/lists");
  expect(within(lists).getByRole("link", { name: "Running low" })).toHaveAttribute("href", "/things/lists?tab=low");
});

test("expiring soon says the date in words, the quantity and the path, and a row leads to the marked item", async () => {
  open("/things/lists");
  await screen.findByRole("link", { name: "Milk" });
  expect(within(row("Milk")).getByText(/^Expired /)).toBeInTheDocument();
  expect(within(row("Milk")).getByText("Quantity: 1")).toBeInTheDocument();
  expect(within(row("Milk")).getByText("Home › Garage")).toBeInTheDocument();
  expect(within(row("Eggs")).getByText(/^Expires today, /)).toBeInTheDocument();
  expect(screen.getByRole("link", { name: "Milk" })).toHaveAttribute("href", `/things/${garage.id}?mark=${milk.id}`);
  const lists = screen.getByRole("navigation", { name: "Lists" });
  expect(within(lists).getByRole("link", { name: "Expiring soon" })).toHaveAttribute("aria-current", "page");
  expect(screen.queryByText("Only the first 200 are shown.")).not.toBeInTheDocument();
});

test("the tabs switch the list, and running low says the numbers in words", async () => {
  const { user } = open("/things/lists");
  await user.click(await screen.findByRole("link", { name: "Running low" }));
  expect(await screen.findByRole("heading", { level: 1, name: "Running low" })).toBeInTheDocument();
  await screen.findByRole("link", { name: "Bulbs" });
  expect(within(row("Bulbs")).getByText("2 left, keep at least 3")).toBeInTheDocument();
  expect(within(row("Bulbs")).getByText("Home › Garage")).toBeInTheDocument();
});

test.each([
  ["/things/lists", "No dates coming up"],
  ["/things/lists?tab=low", "Nothing running low"],
])("%s has a friendly empty state", async (at, title) => {
  const { state } = open(at);
  state.low = [];
  state.expiring = [];
  expect(await screen.findByText(title)).toBeInTheDocument();
});

test.each(["/things/lists", "/things/lists?tab=low"])("%s says when only the first 200 are shown", async (at) => {
  const { state } = open(at);
  state.more = true;
  expect(await screen.findByText("Only the first 200 are shown.")).toBeInTheDocument();
});

test("a failed read offers to try again", async () => {
  let fail = true;
  const { user } = open("/things/lists", {
    "GET /api/v1/expiring-items": () =>
      fail
        ? json(403, { code: "forbidden", message: "No." })
        : json(200, { today: "2027-03-01", items: [], more: false }),
  });
  const retry = await screen.findByRole("button", { name: "Try again" });
  fail = false;
  await user.click(retry);
  expect(await screen.findByText("No dates coming up")).toBeInTheDocument();
});

test('"+" takes the item off the list once the server answers, keeps the keyboard and says so', async () => {
  let release: () => void = () => undefined;
  const wait = new Promise<void>((resolve) => (release = resolve));
  const { state } = open("/things/lists?tab=low", {
    [counts]: async () => {
      await wait;
      state.low = [fuses];
      return json(200, { ...bulbs, path: undefined, quantity: 3 });
    },
  });
  const plus = await screen.findByRole("button", { name: "One more Bulbs" });
  act(() => plus.focus());
  act(() => plus.click());
  expect(within(row("Bulbs")).getByText("3 left, keep at least 3")).toBeInTheDocument();
  await waitFor(() => expect(server.bodies[counts]).toEqual([{ delta: 1 }]), { timeout: 2000 });
  expect(screen.getByRole("link", { name: "Bulbs" })).toBeInTheDocument();
  act(() => release());
  await waitFor(() => expect(screen.queryByRole("link", { name: "Bulbs" })).not.toBeInTheDocument());
  // Never onto a key that counts: the next press would change another item.
  expect(screen.getByRole("link", { name: "Fuses" })).toHaveFocus();
  expect(await screen.findByText("Bulbs is no longer on the list.")).toBeInTheDocument();
});

test("a refused count shows its note", async () => {
  open("/things/lists?tab=low", {
    [counts]: () => json(404, { code: "item_not_found", message: "Gone." }),
  });
  const plus = await screen.findByRole("button", { name: "One more Bulbs" });
  act(() => plus.click());
  expect(
    await screen.findByText("Bulbs isn't there any more, so it was not counted.", undefined, { timeout: 2000 }),
  ).toBeInTheDocument();
});

test.each([
  ["/things/lists", "items.changed", "Eggs"],
  ["/things/lists", "places.changed", "Eggs"],
  ["/things/lists", "household.changed", "Eggs"],
  ["/things/lists?tab=low", "items.changed", "Fuses"],
  ["/things/lists?tab=low", "places.changed", "Fuses"],
])("%s is read again on %s", async (at, type, gone) => {
  const { state } = open(at);
  await screen.findByRole("link", { name: gone });
  const live = socket();
  state.low = [bulbs];
  state.expiring = [milk];
  act(() => live.receive({ type }));
  await waitFor(() => expect(screen.queryByRole("link", { name: gone })).not.toBeInTheDocument());
});

const fuseCounts = `POST /api/v1/items/${fuses.id}/quantity-changes`;
const pause = (ms: number) => act(() => new Promise<void>((resolve) => setTimeout(resolve, ms)));

test("a second tap just after a row left does not count the row that moved under it", async () => {
  const { state } = open("/things/lists?tab=low", {
    [fuseCounts]: () => json(200, { ...fuses, path: undefined, quantity: 2 }),
  });
  await screen.findByRole("link", { name: "Bulbs" });
  const live = socket();
  state.low = [fuses];
  act(() => live.receive({ type: "items.changed" }));
  await waitFor(() => expect(screen.queryByRole("link", { name: "Bulbs" })).not.toBeInTheDocument());
  const plus = screen.getByRole("button", { name: "One more Fuses" });
  act(() => plus.click());
  expect(within(row("Fuses")).getByText("1 left, keep at least 5")).toBeInTheDocument();
  await pause(700);
  act(() => plus.click());
  expect(within(row("Fuses")).getByText("2 left, keep at least 5")).toBeInTheDocument();
});

test("a key held on a row that leaves is released, so its presses are still sent", async () => {
  const { state } = open("/things/lists?tab=low", {
    [counts]: () => json(200, { ...bulbs, path: undefined, quantity: 3 }),
  });
  const plus = await screen.findByRole("button", { name: "One more Bulbs" });
  act(() => plus.click());
  fireEvent.keyDown(plus, { key: "Enter", repeat: true });
  const live = socket();
  state.low = [fuses];
  act(() => live.receive({ type: "items.changed" }));
  await waitFor(() => expect(screen.queryByRole("link", { name: "Bulbs" })).not.toBeInTheDocument());
  await waitFor(() => expect(server.bodies[counts]).toEqual([{ delta: 1 }]), { timeout: countQuietMs + 1000 });
});

test("expiring soon is read again when the household's day changes while the page is open", async () => {
  vi.useFakeTimers({ shouldAdvanceTime: true });
  // 23:59 on 1 March in Paris, the household's time zone.
  vi.setSystemTime(new Date("2027-03-01T22:59:00Z"));
  let today = "2027-03-01";
  open("/things/lists", {
    "GET /api/v1/expiring-items": () => json(200, { today, items: [eggs], more: false }),
  });
  expect(await screen.findByText(/^Expires today, /)).toBeInTheDocument();
  today = "2027-03-02";
  await act(() => vi.advanceTimersByTimeAsync(2 * 60_000));
  expect(await screen.findByText(/^Expired /)).toBeInTheDocument();
});

test("what left while the page was closed is not announced on the way back", async () => {
  const { user, state, client } = open("/things/lists?tab=low");
  await screen.findByRole("link", { name: "Bulbs" });
  await user.click(screen.getByRole("link", { name: "Expiring soon" }));
  await screen.findByRole("link", { name: "Milk" });
  state.low = [fuses];
  await act(() => client.invalidateQueries());
  await user.click(screen.getByRole("link", { name: "Running low" }));
  await waitFor(() => expect(screen.queryByRole("link", { name: "Bulbs" })).not.toBeInTheDocument());
  await pause(100);
  expect(screen.queryByText("Bulbs is no longer on the list.")).not.toBeInTheDocument();
});
