import { act, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { components } from "../../api/gen/schema";
import { FakeWebSocket } from "../../test/fakeWebSocket";
import { json, mockSession, renderApp, sam, testHome } from "../../test/server";

type Item = components["schemas"]["Item"];

const id = (n: number) => `0198b000-0000-7000-8000-0000000000${String(n).padStart(2, "0")}`;
const garage = { id: id(2), name: "Garage", parent_id: testHome.id };
const item = (n: number): Item => ({ id: id(10 + n), place_id: garage.id, name: `Box ${n}`, quantity: n });
const list = `GET /api/v1/places/${garage.id}/items`;

let server: ReturnType<typeof mockSession>;
beforeEach(() => FakeWebSocket.all.splice(0));
afterEach(() => server.restore());

const count = (key: string) => server.requests.filter((request) => request === key).length;

/** A place of five items, two to a page. */
async function open(path = `/things/${garage.id}`, extra: NonNullable<Parameters<typeof mockSession>[1]> = {}) {
  const state = { items: [1, 2, 3, 4, 5].map(item), cursors: [] as (string | null)[] };
  server = mockSession(sam, {
    "GET /api/v1/places": () => json(200, [testHome, garage]),
    [list]: (request) => {
      const cursor = new URL(request.url).searchParams.get("cursor");
      state.cursors.push(cursor);
      const from = Number(cursor ?? 0);
      const next = from + 2;
      return json(200, {
        items: state.items.slice(from, next),
        ...(next < state.items.length ? { next_cursor: String(next) } : {}),
      });
    },
    ...extra,
  });
  const user = userEvent.setup();
  const view = renderApp(path);
  await screen.findByRole("link", { name: "Box 1" });
  return { user, state, ...view };
}
const link = (n: number) => screen.queryByRole("link", { name: `Box ${n}` });
const more = () => screen.getByRole("button", { name: "Show more" });

test("Show more reads the next page, from the keyboard, and the last page moves focus to what came", async () => {
  const { user, state } = await open();
  expect(link(3)).toBeNull();
  more().focus();
  await user.keyboard("{Enter}");
  await waitFor(() => expect(link(4)).not.toBeNull());
  expect(state.cursors).toEqual([null, null, "2"]);
  expect(more()).toHaveFocus();
  await user.keyboard("{Enter}");
  await waitFor(() => expect(link(5)).toHaveFocus());
  expect(screen.queryByRole("button", { name: "Show more" })).toBeNull();
});

test("Show more pressed twice reads once", async () => {
  await open();
  act(() => {
    more().click();
    more().click();
  });
  await waitFor(() => expect(link(4)).not.toBeNull());
  expect(count(list)).toBe(3);
});

test("a live change reads every page shown again", async () => {
  const { user, state } = await open();
  await user.click(more());
  await waitFor(() => expect(link(4)).not.toBeNull());
  const socket = FakeWebSocket.all[0]!;
  act(() => socket.open());
  state.items = [1, 2, 3, 6].map(item);
  act(() => socket.receive({ type: "items.changed" }));
  await waitFor(() => expect(link(6)).not.toBeNull());
  expect(link(4)).toBeNull();
  expect(link(1)).not.toBeNull();
});

test("an item on a later page is counted with its own list's read", async () => {
  const counts = `POST /api/v1/items/${item(3).id}/quantity-changes`;
  const { user } = await open(undefined, { [counts]: () => json(200, { ...item(3), quantity: 4 }) });
  await user.click(more());
  await user.click(await screen.findByRole("button", { name: "One more Box 3" }));
  await waitFor(() => expect(server.bodies[counts]).toEqual([{ delta: 1 }]), { timeout: 2000 });
});

test("a marked item beyond the first page is read, shown and marked", async () => {
  await open(`/things/${garage.id}?mark=${item(5).id}`, {
    [`GET /api/v1/items/${item(5).id}`]: () => json(200, item(5)),
  });
  await waitFor(() => expect(link(5)).toHaveFocus());
  expect(screen.getByText("Highlighted")).toBeInTheDocument();
  expect(screen.queryByRole("button", { name: "Show more" })).toBeNull();
});

test("a marked item that is no longer in the place does not read the whole list", async () => {
  const { state } = await open(`/things/${garage.id}?mark=${item(9).id}`, {
    [`GET /api/v1/items/${item(9).id}`]: () => json(404, { code: "item_not_found", message: "Gone." }),
  });
  await waitFor(() => expect(count(`GET /api/v1/items/${item(9).id}`)).toBe(1));
  expect(state.cursors).toEqual([null]);
  expect(more()).toBeVisible();
});

test("a failed read is said only when it was asked for by Show more", async () => {
  let failing = false;
  let next: string | undefined = "2";
  const { user } = await open(undefined, {
    [list]: () =>
      failing
        ? json(500, { code: "internal", message: "Broken." })
        : json(200, { items: [item(1)], ...(next ? { next_cursor: next } : {}) }),
  });
  const socket = FakeWebSocket.all[0]!;
  act(() => socket.open());
  failing = true;
  const reads = count(list);
  act(() => socket.receive({ type: "items.changed" }));
  await waitFor(() => expect(count(list)).toBeGreaterThan(reads));
  await act(() => new Promise((resolve) => setTimeout(resolve, 100)));
  expect(screen.queryByText(/could not be read further/)).toBeNull();
  await user.click(more());
  expect(await screen.findByText(/could not be read further/)).toBeVisible();

  // The next live read brings the rest: the keyboard stays where the member went since.
  failing = false;
  next = undefined;
  const field = screen.getByLabelText("Add a place inside");
  field.focus();
  act(() => socket.receive({ type: "items.changed" }));
  await waitFor(() => expect(screen.queryByRole("button", { name: "Show more" })).toBeNull());
  expect(field).toHaveFocus();
});
