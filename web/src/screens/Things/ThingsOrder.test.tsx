/** The order and live-read cases of the list of places: what this device asked for against what the server says. */
import { act, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { components } from "../../api/gen/schema";
import { placeKeys } from "../../places/queries";
import { FakeWebSocket } from "../../test/fakeWebSocket";
import { json, mockSession, renderApp, sam, testHome } from "../../test/server";

type Place = components["schemas"]["Place"];

const id = (n: number) => `0198b000-0000-7000-8000-00000000000${n}`;
const room = (n: number, name: string): Place => ({ id: id(n), name, parent_id: testHome.id });
const kitchen = room(1, "Kitchen");
const garage = room(2, "Garage");
const attic = room(3, "Attic");
const garden = room(4, "Garden");
const pool = room(5, "Pool");
const four = [testHome, kitchen, garage, attic, garden];
const put = `PUT /api/v1/places/${testHome.id}/order`;

const error = (status: number, code: string) => json(status, { code, message: "Server words." });

let server: ReturnType<typeof mockSession>;
beforeEach(() => FakeWebSocket.all.splice(0));
afterEach(() => server.restore());

const count = (key: string) => server.requests.filter((request) => request === key).length;
function gate() {
  let open: () => void = () => undefined;
  const passed = new Promise<void>((resolve) => (open = resolve));
  return { open, passed };
}
/** The rooms drawn, top to bottom. */
const names = () =>
  [...document.querySelectorAll("main [data-place-id]")]
    .slice(1)
    .map((row) => row.querySelector("a")?.textContent ?? "");
const listed = () => screen.findByRole("button", { name: "Move Kitchen" });
const handle = (name: string) => screen.getByRole("button", { name: `Move ${name}` });
const sentIds = async (request: Request) => ((await request.json()) as { place_ids: string[] }).place_ids;

type State = { places: Place[] };
/** What the server does with a reorder of the rooms; answers the children, as the contract does. */
function reorder(state: State, ids: string[]) {
  const children = ids.map((wanted) => state.places.find((place) => place.id === wanted)!);
  state.places = [testHome, ...children];
  return children;
}
type Handlers = NonNullable<Parameters<typeof mockSession>[1]>;
async function open(extra: (state: State) => Handlers = () => ({}), places: Place[] = four) {
  const state: State = { places: [...places] };
  server = mockSession(sam, { "GET /api/v1/places": () => json(200, state.places), ...extra(state) });
  const view = renderApp("/things");
  await screen.findByRole("heading", { level: 1, name: "Things" });
  await waitFor(() => expect(FakeWebSocket.all).toHaveLength(1));
  const socket = FakeWebSocket.all[0]!;
  act(() => socket.open());
  const signal = () => act(() => socket.receive({ type: "places.changed" }));
  return { state, signal, user: userEvent.setup(), ...view };
}
const accepting = (state: State): Handlers => ({
  [put]: async (request) => json(200, reorder(state, await sentIds(request))),
});
const listReads = (client: ReturnType<typeof renderApp>["client"]) =>
  client.getQueryState(placeKeys.list)?.dataUpdateCount ?? 0;

test("a handle is a grip of dots that says how to use it", async () => {
  await open();
  await listed();
  expect(handle("Kitchen")).toHaveAccessibleDescription(/up or down arrow/);
  expect(handle("Kitchen").querySelector("svg")).not.toBeNull();
  expect(handle("Kitchen").textContent).toBe("");
});

test("Home and End go to the first or last position; the ends do nothing past themselves", async () => {
  const { user } = await open(accepting);
  await listed();
  handle("Kitchen").focus();
  await user.keyboard("{ArrowUp}");
  expect(count(put)).toBe(0);
  await user.keyboard("{End}");
  expect(names()).toEqual(["Garage", "Attic", "Garden", "Kitchen"]);
  expect(await screen.findByText("Kitchen, position 4 of 4")).toBeInTheDocument();
  await waitFor(() => expect(count(put)).toBe(1));
  await user.keyboard("{Home}");
  await waitFor(() => expect(count(put)).toBe(2));
  expect(names()).toEqual(["Kitchen", "Garage", "Attic", "Garden"]);
  expect(handle("Kitchen")).toHaveFocus();
});

test("presses made while a request is on its way become one next request with the latest order", async () => {
  const first = gate();
  let calls = 0;
  const { user } = await open((state) => ({
    [put]: async (request) => {
      calls += 1;
      const children = reorder(state, await sentIds(request));
      if (calls === 1) await first.passed;
      return json(200, children);
    },
  }));
  await listed();
  handle("Kitchen").focus();
  await user.keyboard("{ArrowDown}");
  await waitFor(() => expect(count(put)).toBe(1));
  await user.keyboard("{ArrowDown}{ArrowDown}{ArrowUp}{ArrowDown}");
  await act(async () => {});
  expect(count(put)).toBe(1); // nothing sent in parallel
  first.open();
  await waitFor(() => expect(count(put)).toBe(2));
  expect(server.bodies[put]![1]).toEqual({ place_ids: [garage.id, attic.id, garden.id, kitchen.id] });
  await waitFor(() => expect(names()).toEqual(["Garage", "Attic", "Garden", "Kitchen"]));
  expect(count(put)).toBe(2);
});

test("orders of two different places waiting together are both sent, one at a time", async () => {
  const shed: Place = { id: id(6), name: "Shed", parent_id: kitchen.id };
  const box: Place = { id: id(7), name: "Box", parent_id: kitchen.id };
  const sent = `PUT /api/v1/places/${kitchen.id}/order`;
  const { user } = await open(
    (state) => ({ ...accepting(state), [sent]: () => json(200, [box, shed]) }),
    [testHome, kitchen, shed, box, garage],
  );
  await listed();
  handle("Shed").focus();
  await user.keyboard("{ArrowDown}");
  handle("Garage").focus();
  await user.keyboard("{ArrowUp}");
  await waitFor(() => expect(count(put)).toBe(1));
  expect(server.bodies[sent]).toEqual([{ place_ids: [box.id, shed.id] }]);
  expect(server.bodies[put]).toEqual([{ place_ids: [garage.id, kitchen.id] }]);
});

test("holding an arrow key sends the order once the key is let go", async () => {
  const six = [...four, pool, room(6, "Porch")];
  const { state } = await open(accepting, six);
  await listed();
  handle("Kitchen").focus();
  vi.useFakeTimers({ shouldAdvanceTime: true });
  try {
    const typing = userEvent.setup({ advanceTimers: vi.advanceTimersByTime });
    for (let i = 0; i < 30; i++) {
      await typing.keyboard(i % 10 < 5 ? "{ArrowDown}" : "{ArrowUp}");
      await act(async () => {
        await vi.advanceTimersByTimeAsync(30);
      });
    }
    expect(count(put)).toBe(0); // still being held
    const final = names();
    await act(async () => {
      await vi.advanceTimersByTimeAsync(400);
    });
    expect(count(put)).toBeGreaterThanOrEqual(1);
    expect(count(put)).toBeLessThanOrEqual(2);
    expect(server.bodies[put]!.at(-1)).toEqual({ place_ids: final.map((n) => six.find((p) => p.name === n)!.id) });
    expect(state.places.slice(1).map((p) => p.name)).toEqual(final);
  } finally {
    vi.useRealTimers();
  }
});

test("a waiting order is sent at once when the screen is left, and when the page is hidden", async () => {
  const { user } = await open(accepting);
  await listed();
  handle("Kitchen").focus();
  await user.keyboard("{ArrowDown}");
  const before = Date.now();
  await user.click(screen.getByRole("link", { name: "Now" }));
  await waitFor(() => expect(count(put)).toBe(1), { interval: 5 });
  expect(Date.now() - before).toBeLessThan(250);
  await user.click(screen.getByRole("link", { name: "Things" }));
  await listed();
  handle("Kitchen").focus();
  await user.keyboard("{ArrowDown}");
  expect(count(put)).toBe(1);
  const hidden = Date.now();
  act(() => window.dispatchEvent(new Event("pagehide")));
  await waitFor(() => expect(count(put)).toBe(2), { interval: 5 });
  expect(Date.now() - hidden).toBeLessThan(250);
});

test("leaving Things and coming back while a reorder is on its way keeps one queue", async () => {
  const first = gate();
  let calls = 0;
  const { user } = await open((state) => ({
    [put]: async (request) => {
      calls += 1;
      const ids = await sentIds(request);
      if (calls === 1) await first.passed;
      return json(200, reorder(state, ids));
    },
  }));
  await listed();
  handle("Kitchen").focus();
  await user.keyboard("{ArrowDown}");
  await waitFor(() => expect(count(put)).toBe(1));
  await user.click(screen.getByRole("link", { name: "Now" }));
  await screen.findByRole("heading", { level: 1, name: "Now" });
  await user.click(screen.getByRole("link", { name: "Things" }));
  await listed();
  expect(names()).toEqual(["Garage", "Kitchen", "Attic", "Garden"]);
  handle("Kitchen").focus();
  await user.keyboard("{ArrowDown}");
  await act(async () => {});
  expect(count(put)).toBe(1); // not sent while the earlier one is out
  first.open();
  await waitFor(() => expect(count(put)).toBe(2));
  expect(server.bodies[put]![1]).toEqual({ place_ids: [garage.id, attic.id, kitchen.id, garden.id] });
  await waitFor(() => expect(names()).toEqual(["Garage", "Attic", "Kitchen", "Garden"]));
});

test("a reorder answered after the session changed does not reach the next session, and its queued order is not sent", async () => {
  const answer = gate();
  const other = [testHome, room(8, "Studio"), room(9, "Loft")];
  const { user } = await open((state) => ({
    [put]: async () => {
      await answer.passed;
      return json(200, [garage, kitchen, attic, garden]);
    },
    "DELETE /api/v1/session": () => {
      state.places = other; // the next household
      return new Response(null, { status: 204 });
    },
    "POST /api/v1/session": () => json(200, sam),
  }));
  await listed();
  handle("Kitchen").focus();
  await user.keyboard("{ArrowDown}");
  await waitFor(() => expect(count(put)).toBe(1));
  await user.keyboard("{ArrowDown}"); // wanted, behind the first
  await user.click(screen.getAllByRole("button", { name: "Sign out" })[0]!);
  await screen.findByRole("heading", { level: 1, name: "Welcome home" });
  await user.type(screen.getByLabelText("Email"), "sam@example.com");
  await user.type(screen.getByLabelText("Password"), "correct horse");
  await user.click(screen.getByRole("button", { name: "Sign in" }));
  await screen.findByRole("heading", { level: 1, name: "Now" });
  await user.click(screen.getByRole("link", { name: "Things" }));
  await screen.findByRole("link", { name: "Studio" });
  const reads = count("GET /api/v1/places");
  answer.open();
  await act(async () => {});
  await new Promise((resolve) => setTimeout(resolve, 20));
  expect(names()).toEqual(["Studio", "Loft"]);
  expect(count(put)).toBe(1);
  expect(count("GET /api/v1/places")).toBe(reads);
});

test.each([
  [409, "places_changed", "The places were changed by someone else, so the list is shown as it is now."],
  [500, "unavailable", "The new order could not be saved, so the list is shown as it is now."],
])(
  "a refused reorder (%i %s) shows what the server holds; the note goes at the next read",
  async (status, code, note) => {
    const { user, state, signal } = await open(() => ({ [put]: () => error(status, code) }));
    await listed();
    state.places = [...four, pool];
    handle("Kitchen").focus();
    await user.keyboard("{ArrowDown}");
    expect(await screen.findByText(note)).toBeInTheDocument();
    await waitFor(() => expect(names()).toEqual(["Kitchen", "Garage", "Attic", "Garden", "Pool"]));
    await act(async () => {});
    expect(screen.getByText(note)).toBeInTheDocument(); // the read the refusal asked for does not clear it
    signal();
    await waitFor(() => expect(screen.queryByText(note)).toBeNull());
  },
);

test("the note about a reorder goes when a room is added", async () => {
  const { user } = await open(() => ({
    [put]: () => error(409, "places_changed"),
    "POST /api/v1/places": () => json(201, pool),
  }));
  await listed();
  handle("Kitchen").focus();
  await user.keyboard("{ArrowDown}");
  await screen.findByText(/changed by someone else/);
  await user.type(screen.getByLabelText("Add a room"), "Pool{Enter}");
  await waitFor(() => expect(screen.queryByText(/changed by someone else/)).toBeNull());
});

test("a reorder that fails when the read that follows fails too puts the last known server order back", async () => {
  let down = false;
  const { user } = await open(() => ({
    "GET /api/v1/places": () => (down ? error(500, "unavailable") : json(200, four)),
    [put]: () => {
      down = true;
      return error(500, "unavailable");
    },
  }));
  await listed();
  handle("Kitchen").focus();
  await user.keyboard("{ArrowDown}");
  expect(await screen.findByText(/could not be saved/)).toBeInTheDocument();
  await waitFor(() => expect(count("GET /api/v1/places")).toBe(2));
  expect(names()).toEqual(["Kitchen", "Garage", "Attic", "Garden"]);
});

test("a saved reorder whose following read fails keeps the saved order; the entry holds only what was read", async () => {
  let down = false;
  const { user, client } = await open((state) => ({
    "GET /api/v1/places": () => (down ? error(500, "unavailable") : json(200, state.places)),
    [put]: async (request) => {
      const children = reorder(state, await sentIds(request));
      down = true;
      return json(200, children);
    },
  }));
  await listed();
  handle("Kitchen").focus();
  await user.keyboard("{ArrowDown}");
  await waitFor(() => expect(client.getQueryState(placeKeys.list)?.status).toBe("error"));
  expect(names()).toEqual(["Garage", "Kitchen", "Attic", "Garden"]);
  expect(client.getQueryData(placeKeys.list)).toEqual(four);
  expect(screen.queryByText(/could not be saved/)).toBeNull();
});

test("a newer order read while this device's reorder was on its way is not overwritten by its late answer", async () => {
  const answer = gate();
  let down = false;
  const { user, signal, state, client } = await open((state) => ({
    "GET /api/v1/places": () => (down ? error(500, "unavailable") : json(200, [...state.places])),
    [put]: async (request) => {
      const children = reorder(state, await sentIds(request));
      await answer.passed;
      return json(200, children);
    },
  }));
  await listed();
  handle("Kitchen").focus();
  await user.keyboard("{ArrowDown}");
  await waitFor(() => expect(count(put)).toBe(1));
  state.places = [...four]; // another device puts Kitchen back on top
  signal();
  await waitFor(() => expect(listReads(client)).toBe(2));
  expect(names()).toEqual(["Garage", "Kitchen", "Attic", "Garden"]); // ours shows while its request is out
  down = true;
  answer.open();
  await waitFor(() => expect(client.getQueryState(placeKeys.list)?.status).toBe("error"));
  expect(names()).toEqual(["Kitchen", "Garage", "Attic", "Garden"]);
});

test("a live signal during a reorder is read, under this device's order", async () => {
  const commit = gate();
  const { user, signal, state } = await open((state) => ({
    [put]: async (request) => {
      const ids = await sentIds(request);
      await commit.passed;
      return json(200, reorder(state, ids));
    },
  }));
  await listed();
  handle("Kitchen").focus();
  await user.keyboard("{ArrowDown}");
  await waitFor(() => expect(count(put)).toBe(1));
  state.places = state.places.map((p) => (p.id === garage.id ? { ...p, name: "Shed" } : p));
  signal();
  await waitFor(() => expect(names()).toEqual(["Shed", "Kitchen", "Attic", "Garden"]));
  commit.open();
  await waitFor(() => expect(count("GET /api/v1/places")).toBe(3));
  await waitFor(() => expect(names()).toEqual(["Shed", "Kitchen", "Attic", "Garden"]));
});

test("a read on its way when a newer signal came is not the one that lands", async () => {
  const held = gate();
  let reads = 0;
  const { signal, state } = await open((state) => ({
    "GET /api/v1/places": async () => {
      reads += 1;
      const snapshot = [...state.places];
      if (reads === 2) await held.passed;
      return json(200, snapshot);
    },
  }));
  await listed();
  signal();
  await waitFor(() => expect(reads).toBe(2));
  state.places = [...four, pool];
  signal();
  await waitFor(() => expect(names()).toContain("Pool"));
  held.open();
  await act(async () => {});
  expect(names()).toContain("Pool");
});

test("a signal during the very first read is followed by a read that started after it", async () => {
  const first = gate();
  let reads = 0;
  const { signal, state } = await open((state) => ({
    "GET /api/v1/places": async () => {
      reads += 1;
      const snapshot = [...state.places];
      if (reads === 1) await first.passed;
      return json(200, snapshot);
    },
  }));
  await waitFor(() => expect(reads).toBe(1));
  expect(screen.getByText("Loading the places…")).toBeInTheDocument();
  state.places = [...four, pool];
  signal();
  first.open();
  await waitFor(() => expect(names()).toEqual(["Kitchen", "Garage", "Attic", "Garden", "Pool"]));
  expect(reads).toBe(2);
});

test("an add is over when the server has answered, not when the list has been read again", async () => {
  const reread = gate();
  let reads = 0;
  const { user } = await open(() => ({
    "GET /api/v1/places": async () => {
      reads += 1;
      if (reads > 1) await reread.passed;
      return json(200, four);
    },
    "POST /api/v1/places": () => json(201, pool),
  }));
  await listed();
  await user.type(screen.getByLabelText("Add a room"), "Pool{Enter}");
  expect(await screen.findByText("Pool added.")).toBeInTheDocument();
  expect(reads).toBe(2);
  expect(screen.getByLabelText("Add a room")).not.toHaveAttribute("readonly");
  expect(screen.getByRole("button", { name: "Add" })).not.toHaveAttribute("aria-disabled");
  reread.open();
});

test("while an add is on its way its field and key are busy, and its answer clears what was sent", async () => {
  const answer = gate();
  const { user } = await open(() => ({
    "POST /api/v1/places": async () => {
      await answer.passed;
      return json(201, pool);
    },
  }));
  await listed();
  const field = screen.getByLabelText("Add a room");
  await user.type(field, "Pool{Enter}");
  await waitFor(() => expect(count("POST /api/v1/places")).toBe(1));
  expect(field).toHaveAttribute("aria-disabled", "true");
  expect(field).toHaveAttribute("readonly");
  expect(screen.getByRole("button", { name: "Add" })).toHaveAttribute("aria-disabled", "true");
  await user.type(field, "Cellar{Enter}");
  expect(field).toHaveValue("Pool");
  answer.open();
  expect(await screen.findByText("Pool added.")).toBeInTheDocument();
  expect(field).toHaveValue("");
  expect(field).toHaveFocus();
  expect(count("POST /api/v1/places")).toBe(1);
});

test.each([
  [422, "invalid_name", "A place needs a name with at least one visible character, up to 40."],
  [500, "unavailable", "That did not work. Try again in a moment."],
])(
  "adding: %i %s is a note tied to the field, which keeps text and focus; typing takes it away",
  async (status, code, note) => {
    const { user } = await open(() => ({ "POST /api/v1/places": () => error(status, code) }));
    await listed();
    const field = screen.getByLabelText("Add a room");
    await user.type(field, "kitchen{Enter}");
    expect(await screen.findByText(note)).toBeInTheDocument();
    expect(field).toHaveValue("kitchen");
    expect(field).toHaveFocus();
    expect(field).toBeInvalid();
    expect(field).toHaveAccessibleDescription(note);
    await user.type(field, "s");
    expect(screen.queryByText(note)).toBeNull();
  },
);

const composed = "\u00e9";
const decomposed = "e\u0301";

test.each([
  ["40 emoji", "🏠".repeat(40), "🏠".repeat(40)],
  ["40 accented letters typed as letter plus accent", decomposed.repeat(40), composed.repeat(40)],
])("adding: %s are 40 characters and are sent trimmed; 41 are not", async (_, typed, sentName) => {
  const { user } = await open(() => ({ "POST /api/v1/places": () => json(201, pool) }));
  await listed();
  const field = screen.getByLabelText("Add a room");
  await user.click(field);
  await user.paste(`  ${typed}  `);
  expect(field).toHaveValue(`  ${typed}  `); // nothing is cut while typing
  await user.click(screen.getByRole("button", { name: "Add" }));
  await waitFor(() => expect(server.bodies["POST /api/v1/places"]).toHaveLength(1));
  expect(server.bodies["POST /api/v1/places"]).toEqual([{ parent_id: testHome.id, name: sentName }]);
  await waitFor(() => expect(field).toHaveValue(""));
  await user.paste(`${typed}x`);
  await user.click(screen.getByRole("button", { name: "Add" }));
  expect(within(document.body).getByText(/up to 40/)).toBeInTheDocument();
  expect(field).toBeInvalid();
  expect(count("POST /api/v1/places")).toBe(1);
});

test("with the last room taken away elsewhere, focus goes from its handle to the add field", async () => {
  const { signal, state } = await open(undefined, [testHome, kitchen]);
  await listed();
  handle("Kitchen").focus();
  state.places = [testHome];
  signal();
  expect(await screen.findByText("No rooms yet")).toBeVisible();
  await waitFor(() => expect(screen.getByLabelText("Add a room")).toHaveFocus());
});
