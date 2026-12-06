import { act, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { components } from "../../api/gen/schema";
import { FakeWebSocket } from "../../test/fakeWebSocket";
import { json, mockSession, renderApp, sam } from "../../test/server";

type Room = components["schemas"]["Room"];

const kitchen: Room = { id: "0198b000-0000-7000-8000-000000000001", name: "Kitchen" };
const garage: Room = { id: "0198b000-0000-7000-8000-000000000002", name: "Garage" };
const attic: Room = { id: "0198b000-0000-7000-8000-000000000003", name: "Attic" };
const garden: Room = { id: "0198b000-0000-7000-8000-000000000004", name: "Garden" };
const four = [kitchen, garage, attic, garden];

const error = (status: number, code: string) => json(status, { code, message: "Server words." });

let server: ReturnType<typeof mockSession>;
afterEach(() => server.restore());

const count = (key: string) => server.requests.filter((request) => request === key).length;
const names = () =>
  within(screen.getByRole("region", { name: "Rooms" }))
    .getAllByRole("listitem")
    .map((item) => item.querySelector("[class*=name]")?.textContent ?? "");
const pressTwice = (button: HTMLElement) =>
  act(() => {
    button.click();
    button.click();
  });
function held<T extends Response>(answer: () => T) {
  let release: () => void = () => undefined;
  const wait = new Promise<void>((resolve) => (release = resolve));
  return { release, handler: async () => (await wait, answer()) };
}

/** The House screen with `rooms` on the server, its live socket open. Extra handlers answer the writes. */
type Handlers = NonNullable<Parameters<typeof mockSession>[1]>;
type State = { rooms: Room[] };
async function open(rooms: Room[], extra: Handlers | ((state: State) => Handlers) = {}) {
  const state: State = { rooms: [...rooms] };
  server = mockSession(sam, { "GET /api/v1/rooms": () => json(200, state.rooms), ...(typeof extra === "function" ? extra(state) : extra) });
  const view = renderApp("/house");
  await screen.findByRole("heading", { level: 1, name: "House" });
  await waitFor(() => expect(FakeWebSocket.all).toHaveLength(1));
  const socket = FakeWebSocket.all[0]!;
  act(() => socket.open());
  return { state, socket, user: userEvent.setup(), ...view };
}
/** The list has been drawn. */
const listed = () => screen.findByRole("button", { name: "Move Kitchen" });
const panel = () => screen.getByRole("region", { name: "Rooms" });
const addField = () => within(panel()).getByLabelText("Add a room");

test("it lists the rooms in the server's order, each with a handle, Rename and Remove", async () => {
  await open(four);
  await listed();
  expect(names()).toEqual(["Kitchen", "Garage", "Attic", "Garden"]);
  for (const room of four) {
    expect(screen.getByRole("button", { name: `Move ${room.name}` })).toBeVisible();
    expect(screen.getByRole("button", { name: `Rename ${room.name}` })).toBeVisible();
    expect(screen.getByRole("button", { name: `Remove ${room.name}` })).toBeVisible();
  }
  expect(screen.getByRole("button", { name: "Move Kitchen" })).toHaveAccessibleDescription(/up or down arrow/);
});

test("the screen speaks of rooms only: Rooms, then Language, then who is signed in", async () => {
  await open(four);
  await listed();
  const headings = screen.getAllByRole("heading", { level: 2 }).map((h) => h.textContent);
  expect(headings).toEqual(["Rooms", "Language"]);
  expect(document.body.textContent).not.toMatch(/member/i);
});

test("with no rooms it says so, and offers the add form", async () => {
  await open([]);
  expect(await screen.findByText("No rooms yet")).toBeVisible();
  expect(within(panel()).queryByRole("list")).toBeNull();
  expect(addField()).toBeVisible();
});

test("adding a room puts it last, empties the field, keeps focus there and announces it", async () => {
  const { state, user } = await open(four, {
    "POST /api/v1/rooms": async (request) => {
      const room = { id: "0198b000-0000-7000-8000-000000000005", name: ((await request.json()) as { name: string }).name };
      state.rooms.push(room);
      return json(201, room);
    },
  });
  await listed();
  await user.type(addField(), "  Pool  ");
  await user.click(screen.getByRole("button", { name: "Add" }));
  await waitFor(() => expect(names()).toEqual(["Kitchen", "Garage", "Attic", "Garden", "Pool"]));
  expect(server.bodies["POST /api/v1/rooms"]).toEqual([{ name: "Pool" }]);
  expect(addField()).toHaveValue("");
  expect(addField()).toHaveFocus();
  expect(await within(panel()).findByText("Pool added.")).toBeInTheDocument();
});

test.each([
  [409, "room_name_taken", "There is already a room with that name. Pick another one."],
  [422, "invalid_name", "A room needs a name with at least one visible character, up to 40."],
  [409, "too_many_rooms", "The house cannot hold more than 100 rooms. Remove one to make space."],
  [500, "unavailable", "That did not work. Try again in a moment."],
])("adding: %i %s shows a plain note under the field, keeps the text and the focus", async (status, code, note) => {
  const { user } = await open(four, { "POST /api/v1/rooms": () => error(status, code) });
  await listed();
  await user.type(addField(), "kitchen");
  await user.click(screen.getByRole("button", { name: "Add" }));
  expect(await within(panel()).findByText(note)).toBeInTheDocument();
  expect(addField()).toHaveValue("kitchen");
  expect(addField()).toHaveFocus();
  expect(addField()).toBeInvalid();
  expect(addField()).toHaveAccessibleDescription(note);
  await user.type(addField(), "s"); // typing again takes the note away
  expect(within(panel()).queryByText(note)).toBeNull();
  expect(names()).toEqual(["Kitchen", "Garage", "Attic", "Garden"]);
});

test("adding a name of only spaces is refused with the same note, without asking the server", async () => {
  const { user } = await open(four);
  await listed();
  await user.type(addField(), "   {Enter}");
  expect(await within(panel()).findByText(/at least one visible character/)).toBeInTheDocument();
  expect(count("POST /api/v1/rooms")).toBe(0);
});

test("a name is trimmed and counted in characters: 40 emoji go to the server, 41 do not and get the note", async () => {
  const { user } = await open(four, (state) => ({
    "POST /api/v1/rooms": async (request) => {
      const room = { id: "0198b000-0000-7000-8000-000000000005", name: ((await request.json()) as { name: string }).name };
      state.rooms.push(room);
      return json(201, room);
    },
  }));
  await listed();
  const forty = "🏠".repeat(40);
  await user.click(addField());
  await user.paste(`  ${forty}  `);
  expect(addField()).toHaveValue(`  ${forty}  `); // nothing is cut while typing
  await user.click(screen.getByRole("button", { name: "Add" }));
  await waitFor(() => expect(names()).toContain(forty));
  expect(server.bodies["POST /api/v1/rooms"]).toEqual([{ name: forty }]);

  await user.paste(`${forty}x`);
  await user.click(screen.getByRole("button", { name: "Add" }));
  expect(await within(panel()).findByText(/up to 40/)).toBeInTheDocument();
  expect(addField()).toHaveValue(`${forty}x`);
  expect(addField()).toHaveFocus();
  expect(addField()).toBeInvalid();
  expect(count("POST /api/v1/rooms")).toBe(1);
});

test("renaming: a name over 40 characters shows the note and sends nothing; the field stays filled and focused", async () => {
  const { user } = await open(four);
  await listed();
  await user.click(screen.getByRole("button", { name: "Rename Garage" }));
  const field = within(panel()).getByLabelText("Room name");
  await user.clear(field);
  await user.paste("y".repeat(41));
  await user.click(screen.getByRole("button", { name: "Save" }));
  expect(await within(panel()).findByText(/up to 40/)).toBeInTheDocument();
  expect(field).toHaveValue("y".repeat(41));
  expect(field).toHaveFocus();
  expect(count(`PATCH /api/v1/rooms/${garage.id}`)).toBe(0);
});

test("adding: two presses send one request", async () => {
  const pool = { id: "0198b000-0000-7000-8000-000000000005", name: "Pool" };
  const answer = held(() => json(201, pool));
  const { user, state } = await open(four, (state) => ({
    "POST /api/v1/rooms": async () => {
      state.rooms.push(pool);
      return answer.handler();
    },
  }));
  void state;
  await listed();
  await user.type(addField(), "Pool");
  pressTwice(screen.getByRole("button", { name: "Add" }));
  answer.release();
  await waitFor(() => expect(names()).toContain("Pool"));
  expect(count("POST /api/v1/rooms")).toBe(1);
});

test("renaming in place: the form takes focus with the name selected; Save sends it, closes, and focus returns to Rename", async () => {
  const { user } = await open(four, (state) => ({
    [`PATCH /api/v1/rooms/${garage.id}`]: async (request) => {
      const room = { id: garage.id, name: ((await request.json()) as { name: string }).name };
      state.rooms = state.rooms.map((r) => (r.id === room.id ? room : r));
      return json(200, room);
    },
  }));
  await listed();
  await user.click(screen.getByRole("button", { name: "Rename Garage" }));
  const field = within(panel()).getByLabelText("Room name");
  expect(field).toHaveFocus();
  expect(field).toHaveValue("Garage");
  await user.clear(field);
  await user.type(field, " Workshop ");
  await user.click(screen.getByRole("button", { name: "Save" }));
  await waitFor(() => expect(names()).toEqual(["Kitchen", "Workshop", "Attic", "Garden"]));
  expect(server.bodies[`PATCH /api/v1/rooms/${garage.id}`]).toEqual([{ name: "Workshop" }]);
  expect(screen.getByRole("button", { name: "Rename Workshop" })).toHaveFocus();
  expect(await within(panel()).findByText("Renamed to Workshop.")).toBeInTheDocument();
});

test("renaming to the same name closes the form without a request", async () => {
  const { user } = await open(four);
  await listed();
  await user.click(screen.getByRole("button", { name: "Rename Garage" }));
  await user.click(screen.getByRole("button", { name: "Save" }));
  expect(screen.getByRole("button", { name: "Rename Garage" })).toHaveFocus();
  expect(server.requests.some((request) => request.startsWith("PATCH"))).toBe(false);
});

test("Cancel and Escape close the form, send nothing and give focus back to Rename", async () => {
  const { user } = await open(four);
  await listed();
  await user.click(screen.getByRole("button", { name: "Rename Garage" }));
  await user.type(within(panel()).getByLabelText("Room name"), " extra");
  await user.click(screen.getByRole("button", { name: "Cancel" }));
  expect(names()).toEqual(["Kitchen", "Garage", "Attic", "Garden"]);
  expect(screen.getByRole("button", { name: "Rename Garage" })).toHaveFocus();

  await user.click(screen.getByRole("button", { name: "Rename Garage" }));
  await user.type(within(panel()).getByLabelText("Room name"), " extra{Escape}");
  expect(within(panel()).queryByLabelText("Room name")).toBeNull();
  expect(names()).toEqual(["Kitchen", "Garage", "Attic", "Garden"]);
  expect(screen.getByRole("button", { name: "Rename Garage" })).toHaveFocus();
  expect(server.requests.some((request) => request.startsWith("PATCH"))).toBe(false);
});

test.each([
  [409, "room_name_taken", "There is already a room with that name. Pick another one."],
  [422, "invalid_name", "A room needs a name with at least one visible character, up to 40."],
])("renaming: %i %s shows a plain note under the field, keeps the text and the focus", async (status, code, note) => {
  const { user } = await open(four, { [`PATCH /api/v1/rooms/${garage.id}`]: () => error(status, code) });
  await listed();
  await user.click(screen.getByRole("button", { name: "Rename Garage" }));
  const field = within(panel()).getByLabelText("Room name");
  await user.clear(field);
  await user.type(field, "Kitchen");
  await user.click(screen.getByRole("button", { name: "Save" }));
  expect(await within(panel()).findByText(note)).toBeInTheDocument();
  expect(field).toHaveValue("Kitchen");
  expect(field).toHaveFocus();
  expect(field).toBeInvalid();
});

test("renaming a room someone else removed is not an error: the form closes and the list refreshes", async () => {
  const { user, state } = await open(four, { [`PATCH /api/v1/rooms/${garage.id}`]: () => error(404, "room_not_found") });
  await listed();
  state.rooms = [kitchen, attic, garden];
  await user.click(screen.getByRole("button", { name: "Rename Garage" }));
  await user.type(within(panel()).getByLabelText("Room name"), "x");
  await user.click(screen.getByRole("button", { name: "Save" }));
  await waitFor(() => expect(names()).toEqual(["Kitchen", "Attic", "Garden"]));
  expect(within(panel()).queryByLabelText("Room name")).toBeNull();
  expect(count("GET /api/v1/rooms")).toBe(2);
});

test("renaming: two presses on Save send one request", async () => {
  const answer = held(() => json(200, { id: garage.id, name: "Shed" }));
  const { user } = await open(four, (state) => ({
    [`PATCH /api/v1/rooms/${garage.id}`]: async () => {
      state.rooms = state.rooms.map((r) => (r.id === garage.id ? { ...r, name: "Shed" } : r));
      return answer.handler();
    },
  }));
  await listed();
  await user.click(screen.getByRole("button", { name: "Rename Garage" }));
  const field = within(panel()).getByLabelText("Room name");
  await user.clear(field);
  await user.type(field, "Shed");
  pressTwice(screen.getByRole("button", { name: "Save" }));
  answer.release();
  await waitFor(() => expect(names()).toContain("Shed"));
  expect(count(`PATCH /api/v1/rooms/${garage.id}`)).toBe(1);
});

test("removing asks first, naming the room; Keep it sends nothing and returns focus to the key", async () => {
  const { user } = await open(four);
  await listed();
  await user.click(screen.getByRole("button", { name: "Remove Garage" }));
  const dialog = await screen.findByRole("dialog", { name: "Remove Garage?" });
  expect(within(dialog).getByText("Tasks in this room keep going, just without a room.")).toBeInTheDocument();
  expect(within(dialog).getByRole("button", { name: "Keep it" })).toHaveFocus();
  await user.click(within(dialog).getByRole("button", { name: "Keep it" }));
  expect(screen.queryByRole("dialog")).toBeNull();
  expect(names()).toEqual(["Kitchen", "Garage", "Attic", "Garden"]);
  expect(screen.getByRole("button", { name: "Remove Garage" })).toHaveFocus();
  expect(server.requests.some((request) => request.startsWith("DELETE"))).toBe(false);
});

test("removing: Remove room deletes it, announces it, and focus goes to the next row's Rename key", async () => {
  const { user } = await open(four, (state) => ({
    [`DELETE /api/v1/rooms/${garage.id}`]: () => {
      state.rooms = state.rooms.filter((r) => r.id !== garage.id);
      return new Response(null, { status: 204 });
    },
  }));
  await listed();
  await user.click(screen.getByRole("button", { name: "Remove Garage" }));
  await user.click(await screen.findByRole("button", { name: "Remove room" }));
  await waitFor(() => expect(names()).toEqual(["Kitchen", "Attic", "Garden"]));
  expect(screen.queryByRole("dialog")).toBeNull();
  expect(screen.getByRole("button", { name: "Rename Attic" })).toHaveFocus();
  expect(await within(panel()).findByText("Garage removed.")).toBeInTheDocument();
});

test("removing the last row of the list moves focus to the one before it; removing the only room moves it to the add field", async () => {
  const { user } = await open([kitchen, garage], (state) => ({
    [`DELETE /api/v1/rooms/${garage.id}`]: () => {
      state.rooms = state.rooms.filter((r) => r.id !== garage.id);
      return new Response(null, { status: 204 });
    },
    [`DELETE /api/v1/rooms/${kitchen.id}`]: () => {
      state.rooms = state.rooms.filter((r) => r.id !== kitchen.id);
      return new Response(null, { status: 204 });
    },
  }));
  await listed();
  await user.click(screen.getByRole("button", { name: "Remove Garage" }));
  await user.click(await screen.findByRole("button", { name: "Remove room" }));
  await waitFor(() => expect(names()).toEqual(["Kitchen"]));
  expect(screen.getByRole("button", { name: "Rename Kitchen" })).toHaveFocus();
  await user.click(screen.getByRole("button", { name: "Remove Kitchen" }));
  await user.click(await screen.findByRole("button", { name: "Remove room" }));
  expect(await screen.findByText("No rooms yet")).toBeVisible();
  expect(addField()).toHaveFocus();
});

test("removing a room someone else already removed is not an error: the list refreshes and the dialog closes", async () => {
  const { user, state } = await open(four, { [`DELETE /api/v1/rooms/${garage.id}`]: () => error(404, "room_not_found") });
  await listed();
  state.rooms = [kitchen, attic, garden];
  await user.click(screen.getByRole("button", { name: "Remove Garage" }));
  await user.click(await screen.findByRole("button", { name: "Remove room" }));
  await waitFor(() => expect(names()).toEqual(["Kitchen", "Attic", "Garden"]));
  expect(screen.queryByRole("dialog")).toBeNull();
});

test("removing: another failure keeps the dialog open with a plain note", async () => {
  const { user } = await open(four, { [`DELETE /api/v1/rooms/${garage.id}`]: () => error(500, "unavailable") });
  await listed();
  await user.click(screen.getByRole("button", { name: "Remove Garage" }));
  await user.click(await screen.findByRole("button", { name: "Remove room" }));
  expect(await screen.findByText("That did not work. Try again in a moment.")).toBeInTheDocument();
  expect(screen.getByRole("dialog")).toBeInTheDocument();
  expect(names()).toContain("Garage");
});

test("removing: two presses on Remove room send one request", async () => {
  const answer = held(() => new Response(null, { status: 204 }));
  const { user } = await open(four, (state) => ({
    [`DELETE /api/v1/rooms/${garage.id}`]: async () => {
      state.rooms = state.rooms.filter((r) => r.id !== garage.id);
      return answer.handler();
    },
  }));
  await listed();
  await user.click(screen.getByRole("button", { name: "Remove Garage" }));
  pressTwice(await screen.findByRole("button", { name: "Remove room" }));
  answer.release();
  await waitFor(() => expect(names()).not.toContain("Garage"));
  expect(count(`DELETE /api/v1/rooms/${garage.id}`)).toBe(1);
});

/** What the server does with a reorder: the household's order becomes the one asked for. */
function reorderState(state: State, ids: string[]): Room[] {
  state.rooms = ids.map((id) => four.find((r) => r.id === id)!);
  return state.rooms;
}
const handle = (name: string) => screen.getByRole("button", { name: `Move ${name}` });

test("the handle moves a room with the arrow keys at once, announces the place, and keeps focus on it", async () => {
  const answer = held(() => json(200, [garage, kitchen, attic, garden]));
  const { user } = await open(four, (state) => ({
    "PUT /api/v1/room-order": async (request) => {
      reorderState(state, ((await request.json()) as { roomIds: string[] }).roomIds);
      return answer.handler();
    },
  }));
  await listed();
  handle("Kitchen").focus();
  await user.keyboard("{ArrowDown}");
  expect(names()).toEqual(["Garage", "Kitchen", "Attic", "Garden"]); // before the server answered
  expect(handle("Kitchen")).toHaveFocus();
  expect(await within(panel()).findByText("Kitchen, position 2 of 4")).toBeInTheDocument();
  answer.release();
  await waitFor(() => expect(server.bodies["PUT /api/v1/room-order"]).toEqual([{ roomIds: [garage.id, kitchen.id, attic.id, garden.id] }]));
  expect(names()).toEqual(["Garage", "Kitchen", "Attic", "Garden"]);
});

test("Home and End send a room to the first or last place; the ends do nothing past themselves", async () => {
  const { user } = await open(four, (state) => ({ "PUT /api/v1/room-order": async (request) => json(200, reorderState(state, ((await request.json()) as { roomIds: string[] }).roomIds)) }));
  await listed();
  handle("Kitchen").focus();
  await user.keyboard("{ArrowUp}");
  expect(count("PUT /api/v1/room-order")).toBe(0);
  await user.keyboard("{End}");
  await waitFor(() => expect(names()).toEqual(["Garage", "Attic", "Garden", "Kitchen"]));
  expect(handle("Kitchen")).toHaveFocus();
  expect(await within(panel()).findByText("Kitchen, position 4 of 4")).toBeInTheDocument();
  await user.keyboard("{Home}");
  await waitFor(() => expect(names()).toEqual(["Kitchen", "Garage", "Attic", "Garden"]));
  expect(count("PUT /api/v1/room-order")).toBe(2);
});

test("presses made while a request is on its way become one next request with the latest order", async () => {
  const first = held(() => json(200, [garage, kitchen, attic, garden]));
  let calls = 0;
  const { user } = await open(four, (state) => ({
    "PUT /api/v1/room-order": async (request) => {
      calls += 1;
      const ids = ((await request.json()) as { roomIds: string[] }).roomIds;
      reorderState(state, ids);
      return calls === 1 ? first.handler() : json(200, state.rooms);
    },
  }));
  await listed();
  handle("Kitchen").focus();
  await user.keyboard("{ArrowDown}"); // goes out at once
  await waitFor(() => expect(count("PUT /api/v1/room-order")).toBe(1));
  await user.keyboard("{ArrowDown}{ArrowDown}{ArrowUp}{ArrowDown}"); // four more presses while it is held
  expect(names()).toEqual(["Garage", "Attic", "Garden", "Kitchen"]);
  await act(async () => {});
  expect(count("PUT /api/v1/room-order")).toBe(1); // nothing was sent in parallel
  first.release();
  await waitFor(() => expect(count("PUT /api/v1/room-order")).toBe(2));
  expect(server.bodies["PUT /api/v1/room-order"]![1]).toEqual({ roomIds: [garage.id, attic.id, garden.id, kitchen.id] });
  await waitFor(() => expect(names()).toEqual(["Garage", "Attic", "Garden", "Kitchen"]));
  await act(async () => {});
  expect(count("PUT /api/v1/room-order")).toBe(2); // one request for all of the held presses
});

test.each([
  [409, "rooms_changed", "The rooms were changed by someone else, so the list is shown as it is now."],
  [500, "unavailable", "The new order could not be saved, so the list is shown as it is now."],
])("a refused reorder (%i %s) puts the list back to what the server holds, with a plain note", async (status, code, note) => {
  const { user, state } = await open(four, { "PUT /api/v1/room-order": () => error(status, code) });
  await listed();
  state.rooms = [kitchen, garage, attic, garden, { id: "0198b000-0000-7000-8000-000000000009", name: "Cellar" }];
  handle("Kitchen").focus();
  await user.keyboard("{ArrowDown}");
  expect(await within(panel()).findByText(note)).toBeInTheDocument();
  await waitFor(() => expect(names()).toEqual(["Kitchen", "Garage", "Attic", "Garden", "Cellar"]));
  expect(count("GET /api/v1/rooms")).toBe(2);
});

const signal = (socket: FakeWebSocket) => act(() => socket.receive({ type: "rooms.changed" }));

test("a live signal reads the list again, and an open rename form keeps what was typed", async () => {
  const { user, socket, state } = await open(four);
  await listed();
  await user.click(screen.getByRole("button", { name: "Rename Garage" }));
  const field = within(panel()).getByLabelText("Room name");
  await user.clear(field);
  await user.type(field, "Work");
  const pool = { id: "0198b000-0000-7000-8000-000000000005", name: "Pool" };
  state.rooms = [pool, kitchen, { ...garage, name: "Garage 2" }, garden];
  signal(socket);
  await waitFor(() => expect(within(panel()).getByText("Pool")).toBeInTheDocument());
  expect(count("GET /api/v1/rooms")).toBe(2);
  expect(within(panel()).getByLabelText("Room name")).toBe(field); // the same field, not a new one
  expect(field).toHaveValue("Work");
  expect(field).toHaveFocus();
  expect(within(panel()).queryByText("Attic")).toBeNull();
});

test("a live signal about the room being renamed here, removed elsewhere, closes the form with its row", async () => {
  const { user, socket, state } = await open(four);
  await listed();
  await user.click(screen.getByRole("button", { name: "Rename Garage" }));
  state.rooms = [kitchen, attic, garden];
  signal(socket);
  await waitFor(() => expect(names()).toEqual(["Kitchen", "Attic", "Garden"]));
  expect(within(panel()).queryByLabelText("Room name")).toBeNull();
});

test("a read that was on its way when a newer signal came is not the one that lands", async () => {
  const gate = held(() => json(200, []));
  let reads = 0;
  const { socket, state } = await open(four, (state) => ({
    "GET /api/v1/rooms": async () => {
      reads += 1;
      const snapshot = [...state.rooms];
      if (reads === 2) await gate.handler(); // the read the first signal starts, held
      return json(200, snapshot);
    },
  }));
  await listed();
  signal(socket); // read 2, with the old list, held
  await waitFor(() => expect(reads).toBe(2));
  const pool = { id: "0198b000-0000-7000-8000-000000000005", name: "Pool" };
  state.rooms = [...four, pool];
  signal(socket); // read 3, with the new list
  await waitFor(() => expect(names()).toContain("Pool"));
  gate.release(); // the old read answers late
  await act(async () => {});
  expect(names()).toEqual(["Kitchen", "Garage", "Attic", "Garden", "Pool"]);
});

test("a live signal that arrives while this device's reorder is on its way does not undo it, and the list is read when it settles", async () => {
  const answer = held(() => json(200, [garage, kitchen, attic, garden]));
  const { user, socket, state } = await open(four, (state) => ({
    "PUT /api/v1/room-order": async (request) => {
      reorderState(state, ((await request.json()) as { roomIds: string[] }).roomIds);
      return answer.handler();
    },
  }));
  await listed();
  handle("Kitchen").focus();
  await user.keyboard("{ArrowDown}");
  await waitFor(() => expect(count("PUT /api/v1/room-order")).toBe(1));
  // Somebody else renames Garage after our reorder committed, and the read that follows says the old order's names.
  state.rooms = [garage, kitchen, attic, garden].map((r) => (r.id === garage.id ? { ...r, name: "Shed" } : r));
  signal(socket);
  await act(async () => {});
  expect(names()).toEqual(["Garage", "Kitchen", "Attic", "Garden"]); // our order is what shows while it is pending
  answer.release();
  await waitFor(() => expect(names()).toEqual(["Shed", "Kitchen", "Attic", "Garden"])); // the newer name is not lost
});

test("a rename's answer that comes after a newer name arrived by signal does not bring the older name back", async () => {
  const answer = held(() => json(200, { id: garage.id, name: "Workshop" }));
  const { user, socket, state } = await open(four, (state) => ({
    [`PATCH /api/v1/rooms/${garage.id}`]: async () => {
      state.rooms = state.rooms.map((r) => (r.id === garage.id ? { ...r, name: "Workshop" } : r));
      return answer.handler();
    },
  }));
  await listed();
  await user.click(screen.getByRole("button", { name: "Rename Garage" }));
  const field = within(panel()).getByLabelText("Room name");
  await user.clear(field);
  await user.type(field, "Workshop{Enter}");
  await waitFor(() => expect(count(`PATCH /api/v1/rooms/${garage.id}`)).toBe(1));
  state.rooms = state.rooms.map((r) => (r.id === garage.id ? { ...r, name: "Shed" } : r)); // another member, after ours
  signal(socket);
  await waitFor(() => expect(count("GET /api/v1/rooms")).toBe(2));
  answer.release();
  await waitFor(() => expect(within(panel()).queryByLabelText("Room name")).toBeNull());
  expect(names()).toEqual(["Kitchen", "Shed", "Attic", "Garden"]);
});

test("a reorder answered after the session changed does not reach the next session's list, and its queued order is not sent", async () => {
  const user = userEvent.setup();
  const answer = held(() => json(200, [garage, kitchen, attic, garden]));
  const other = [{ id: "0198b000-0000-7000-8000-0000000000a1", name: "Studio" }, { id: "0198b000-0000-7000-8000-0000000000a2", name: "Loft" }];
  const house = { rooms: [...four] };
  server = mockSession(sam, {
    "GET /api/v1/rooms": () => json(200, house.rooms),
    "PUT /api/v1/room-order": answer.handler,
    "DELETE /api/v1/session": () => new Response(null, { status: 204 }),
    "POST /api/v1/session": () => json(200, sam),
  });
  renderApp("/house");
  await screen.findByRole("heading", { level: 1, name: "House" });
  await listed();
  handle("Kitchen").focus();
  await user.keyboard("{ArrowDown}");
  await waitFor(() => expect(count("PUT /api/v1/room-order")).toBe(1));
  await user.keyboard("{ArrowDown}"); // wanted, behind the first
  await user.click(screen.getAllByRole("button", { name: "Sign out" })[0]!);
  await screen.findByRole("heading", { level: 1, name: "Welcome home" });
  house.rooms = other; // the next household
  await user.type(screen.getByLabelText("Email"), "sam@example.com");
  await user.type(screen.getByLabelText("Password"), "correct horse");
  await user.click(screen.getByRole("button", { name: "Sign in" }));
  await screen.findByRole("heading", { level: 1, name: "Now" });
  await user.click(screen.getAllByRole("link", { name: "House" })[0]!);
  await screen.findByText("Studio");
  answer.release();
  await act(async () => {});
  await new Promise((resolve) => setTimeout(resolve, 20));
  expect(names()).toEqual(["Studio", "Loft"]);
  expect(count("PUT /api/v1/room-order")).toBe(1); // the queued order never left
  expect(count("GET /api/v1/rooms")).toBe(2); // and no read was asked by the old session's end
});

test("leaving House and coming back while a reorder is on its way keeps one queue: the later press waits for the earlier request", async () => {
  const first = held(() => json(200, [garage, kitchen, attic, garden]));
  let calls = 0;
  const { user } = await open(four, (state) => ({
    "PUT /api/v1/room-order": async (request) => {
      calls += 1;
      const ids = ((await request.json()) as { roomIds: string[] }).roomIds;
      if (calls === 1) await first.handler();
      reorderState(state, ids);
      return json(200, state.rooms);
    },
  }));
  await listed();
  handle("Kitchen").focus();
  await user.keyboard("{ArrowDown}");
  await waitFor(() => expect(count("PUT /api/v1/room-order")).toBe(1));
  await user.click(screen.getAllByRole("link", { name: "Now" })[0]!);
  await screen.findByRole("heading", { level: 1, name: "Now" });
  await user.click(screen.getAllByRole("link", { name: "House" })[0]!);
  await listed();
  expect(names()).toEqual(["Garage", "Kitchen", "Attic", "Garden"]); // the order of this device still shows
  handle("Kitchen").focus();
  await user.keyboard("{ArrowDown}");
  await act(async () => {});
  expect(count("PUT /api/v1/room-order")).toBe(1); // not sent while the earlier one is out
  first.release();
  await waitFor(() => expect(count("PUT /api/v1/room-order")).toBe(2));
  expect(server.bodies["PUT /api/v1/room-order"]![1]).toEqual({ roomIds: [garage.id, attic.id, kitchen.id, garden.id] });
  await waitFor(() => expect(names()).toEqual(["Garage", "Attic", "Kitchen", "Garden"]));
});

test("a reorder that fails when the read that follows fails too puts the last known server order back, with the plain note", async () => {
  let down = false;
  const { user } = await open(four, {
    "GET /api/v1/rooms": () => (down ? error(500, "unavailable") : json(200, four)),
    "PUT /api/v1/room-order": () => {
      down = true;
      return error(500, "unavailable");
    },
  });
  await listed();
  handle("Kitchen").focus();
  await user.keyboard("{ArrowDown}");
  expect(await within(panel()).findByText("The new order could not be saved, so the list is shown as it is now.")).toBeInTheDocument();
  await waitFor(() => expect(count("GET /api/v1/rooms")).toBe(2));
  expect(names()).toEqual(["Kitchen", "Garage", "Attic", "Garden"]);
});

test("a add whose answer comes after the field was typed in again keeps what was typed", async () => {
  const pool = { id: "0198b000-0000-7000-8000-000000000005", name: "Pool" };
  const answer = held(() => json(201, pool));
  const { user } = await open(four, (state) => ({
    "POST /api/v1/rooms": async () => {
      state.rooms.push(pool);
      return answer.handler();
    },
  }));
  await listed();
  await user.type(addField(), "Pool{Enter}");
  await waitFor(() => expect(count("POST /api/v1/rooms")).toBe(1));
  await user.clear(addField());
  await user.type(addField(), "Cellar");
  answer.release();
  await waitFor(() => expect(names()).toContain("Pool"));
  expect(addField()).toHaveValue("Cellar");
});

test("a rename's answer does not close a form opened again after the first was cancelled", async () => {
  const answer = held(() => json(200, { id: garage.id, name: "Shed" }));
  const { user } = await open(four, (state) => ({
    [`PATCH /api/v1/rooms/${garage.id}`]: async () => {
      state.rooms = state.rooms.map((r) => (r.id === garage.id ? { ...r, name: "Shed" } : r));
      return answer.handler();
    },
  }));
  await listed();
  await user.click(screen.getByRole("button", { name: "Rename Garage" }));
  const field = within(panel()).getByLabelText("Room name");
  await user.clear(field);
  await user.type(field, "Shed{Enter}");
  await waitFor(() => expect(count(`PATCH /api/v1/rooms/${garage.id}`)).toBe(1));
  await user.click(screen.getByRole("button", { name: "Cancel" }));
  await user.click(screen.getByRole("button", { name: "Rename Garage" }));
  await user.type(within(panel()).getByLabelText("Room name"), "{Backspace}x");
  answer.release();
  await waitFor(() => expect(count("GET /api/v1/rooms")).toBe(2)); // the answer has settled
  expect(within(panel()).getByLabelText("Room name")).toBeInTheDocument(); // the newer form is still open
});

test("a removal's answer does not close the confirmation of another room opened after the first was dismissed", async () => {
  const answer = held(() => new Response(null, { status: 204 }));
  const { user } = await open(four, (state) => ({
    [`DELETE /api/v1/rooms/${garage.id}`]: async () => {
      state.rooms = state.rooms.filter((r) => r.id !== garage.id);
      return answer.handler();
    },
  }));
  await listed();
  await user.click(screen.getByRole("button", { name: "Remove Garage" }));
  await user.click(await screen.findByRole("button", { name: "Remove room" }));
  await waitFor(() => expect(count(`DELETE /api/v1/rooms/${garage.id}`)).toBe(1));
  await user.click(screen.getByRole("button", { name: "Keep it" }));
  await user.click(screen.getByRole("button", { name: "Remove Attic" }));
  expect(await screen.findByRole("dialog", { name: "Remove Attic?" })).toBeInTheDocument();
  answer.release();
  await waitFor(() => expect(names()).not.toContain("Garage"));
  expect(screen.getByRole("dialog", { name: "Remove Attic?" })).toBeInTheDocument();
});

test("a room removed by someone else while its handle has focus moves focus to the next room's handle", async () => {
  const { socket, state } = await open(four);
  await listed();
  handle("Garage").focus();
  state.rooms = [kitchen, attic, garden];
  signal(socket);
  await waitFor(() => expect(names()).toEqual(["Kitchen", "Attic", "Garden"]));
  await waitFor(() => expect(handle("Attic")).toHaveFocus());
});

test("a room removed by someone else while its rename field has focus moves focus to a neighbour's Rename key; with none left, to the add field", async () => {
  const { user, socket, state } = await open([kitchen, garage]);
  await listed();
  await user.click(screen.getByRole("button", { name: "Rename Garage" }));
  state.rooms = [kitchen];
  signal(socket);
  await waitFor(() => expect(names()).toEqual(["Kitchen"]));
  await waitFor(() => expect(screen.getByRole("button", { name: "Rename Kitchen" })).toHaveFocus());
  handle("Kitchen").focus();
  state.rooms = [];
  signal(socket);
  expect(await screen.findByText("No rooms yet")).toBeVisible();
  await waitFor(() => expect(addField()).toHaveFocus());
});

test("a removal that fails says so in a polite status inside the dialog", async () => {
  const { user } = await open(four, { [`DELETE /api/v1/rooms/${garage.id}`]: () => error(500, "unavailable") });
  await listed();
  await user.click(screen.getByRole("button", { name: "Remove Garage" }));
  const dialog = await screen.findByRole("dialog");
  const status = within(dialog).getByRole("status");
  expect(status).toHaveAttribute("aria-live", "polite");
  expect(status).toBeEmptyDOMElement(); // there before the failure, so a reader is listening
  await user.click(within(dialog).getByRole("button", { name: "Remove room" }));
  expect(await within(status).findByText("That did not work. Try again in a moment.")).toBeInTheDocument();
});

test("the handle shows a grip of dots, not text", async () => {
  await open(four);
  await listed();
  const grip = handle("Kitchen").querySelector("svg");
  expect(grip).not.toBeNull();
  expect(handle("Kitchen").textContent).toBe("");
});

test("a failed list shows a plain note with Try again", async () => {
  server = mockSession(sam, { "GET /api/v1/rooms": () => error(500, "unavailable") });
  const view = renderApp("/house");
  const user = userEvent.setup();
  expect(await screen.findByText("The rooms could not be loaded.")).toBeInTheDocument();
  expect(view.container).toBeTruthy();
  await user.click(screen.getByRole("button", { name: "Try again" }));
  await waitFor(() => expect(count("GET /api/v1/rooms")).toBeGreaterThan(1));
});
