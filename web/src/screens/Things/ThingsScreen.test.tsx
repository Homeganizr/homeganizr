import { act, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { onlineManager } from "@tanstack/react-query";
import type { components } from "../../api/gen/schema";
import { placeKeys } from "../../places/queries";
import { FakeWebSocket } from "../../test/fakeWebSocket";
import { json, mockSession, renderApp, sam, testHome } from "../../test/server";

type Place = components["schemas"]["Place"];

const id = (n: number) => `0198b000-0000-7000-8000-00000000000${n}`;
const kitchen: Place = { id: id(1), name: "Kitchen", parent_id: testHome.id };
const garage: Place = { id: id(2), name: "Garage", parent_id: testHome.id };
const cupboard: Place = { id: id(3), name: "Cupboard", parent_id: garage.id };
const shelf: Place = { id: id(4), name: "Shelf", parent_id: cupboard.id };
const attic: Place = { id: id(5), name: "Attic", parent_id: testHome.id };
const house = [testHome, kitchen, garage, cupboard, shelf, attic];

const error = (status: number, code: string) => json(status, { code, message: "Server words." });

let server: ReturnType<typeof mockSession>;
beforeEach(() => FakeWebSocket.all.splice(0));
afterEach(() => server.restore());

const count = (key: string) => server.requests.filter((request) => request === key).length;
const pressTwice = (element: HTMLElement) =>
  act(() => {
    element.click();
    element.click();
  });
function held<T extends Response>(answer: () => T) {
  let release: () => void = () => undefined;
  const wait = new Promise<void>((resolve) => (release = resolve));
  return { release, handler: async () => (await wait, answer()) };
}

type Handlers = NonNullable<Parameters<typeof mockSession>[1]>;
type State = { places: Place[] };
async function open(path: string, extra: (state: State) => Handlers = () => ({}), places: Place[] = house) {
  const state: State = { places: [...places] };
  server = mockSession(sam, { "GET /api/v1/places": () => json(200, state.places), ...extra(state) });
  const user = userEvent.setup();
  const view = renderApp(path);
  await screen.findByRole("heading", { level: 1 });
  const signal = () => {
    const socket = FakeWebSocket.all[0]!;
    act(() => socket.open());
    act(() => socket.receive({ type: "places.changed" }));
  };
  return { user, state, signal, ...view };
}

/** The names of the places drawn, top to bottom. */
const drawn = () =>
  [...document.querySelectorAll("main [data-place-id]")].map((row) => row.querySelector("a")?.textContent);
const handle = (name: string) => screen.getByRole("button", { name: `Move ${name}` });
const listed = () => screen.findByRole("link", { name: "Kitchen" });

describe("the tree", () => {
  test("shows Home, the rooms and what is inside them, and a branch closes and stays closed", async () => {
    const { user } = await open("/things");
    await listed();
    expect(drawn()).toEqual(["Home", "Kitchen", "Garage", "Cupboard", "Shelf", "Attic"]);
    expect(screen.queryByRole("button", { name: "Move Home" })).toBeNull();
    const fold = screen.getByRole("button", { name: "Places inside Garage" });
    expect(fold).toHaveAttribute("aria-expanded", "true");
    await user.click(fold);
    expect(drawn()).toEqual(["Home", "Kitchen", "Garage", "Attic"]);
    expect(screen.getByRole("button", { name: "Places inside Garage" })).toBe(fold);
    expect(fold).toHaveAttribute("aria-expanded", "false");
    await user.click(screen.getByRole("link", { name: "Kitchen" }));
    await screen.findByRole("heading", { level: 1, name: "Kitchen" });
    await user.click(within(screen.getByRole("navigation", { name: "Path" })).getByRole("link", { name: "Things" }));
    expect(await screen.findByRole("button", { name: "Places inside Garage" })).toHaveAttribute(
      "aria-expanded",
      "false",
    );
  });

  test("is reached from the menu, between All tasks and House", async () => {
    const { user } = await open("/now");
    const main = screen.getByRole("navigation", { name: "Main" });
    const names = within(main)
      .getAllByRole("link")
      .map((link) => link.textContent);
    expect(names.slice(0, 5)).toEqual(["Now", "Upcoming", "All tasks", "Things", "House"]);
    await user.click(within(main).getByRole("link", { name: "Things" }));
    await screen.findByRole("heading", { level: 1, name: "Things" });
  });

  test("with no rooms it says so", async () => {
    await open("/things", undefined, [testHome]);
    expect(await screen.findByText("No rooms yet")).toBeVisible();
  });

  test("a failed read says so, and Try again pressed twice reads once", async () => {
    let fail = true;
    const answer = held(() => json(200, house));
    await open("/things", () => ({
      "GET /api/v1/places": () => (fail ? error(500, "unavailable") : answer.handler()),
    }));
    await screen.findByText("The places could not be loaded.");
    fail = false;
    const reads = count("GET /api/v1/places");
    pressTwice(screen.getByRole("button", { name: "Try again" }));
    answer.release();
    await listed();
    expect(count("GET /api/v1/places")).toBe(reads + 1);
  });

  test("a live signal reads the tree again; a focused row taken away hands focus to a neighbour", async () => {
    const { state, signal } = await open("/things");
    await listed();
    handle("Kitchen").focus();
    state.places = house.filter((place) => place.id !== kitchen.id);
    signal();
    await waitFor(() => expect(screen.queryByRole("link", { name: "Kitchen" })).toBeNull());
    expect(handle("Garage")).toHaveFocus();
  });
});

describe("adding a room", () => {
  const post = "POST /api/v1/places";
  const field = () => screen.getByLabelText("Add a room");

  test("sends it into Home, once for two presses, announces it and keeps focus in the empty field", async () => {
    const hall = { id: id(9), name: "Hall", parent_id: testHome.id };
    const answer = held(() => json(201, hall));
    const { user, state } = await open("/things", (state) => ({
      [post]: async () => {
        const response = await answer.handler();
        state.places = [...state.places, hall];
        return response;
      },
    }));
    await listed();
    await user.type(field(), "  Hall ");
    pressTwice(screen.getByRole("button", { name: "Add" }));
    await user.type(field(), "{Enter}");
    answer.release();
    expect(await screen.findByText("Hall added.")).toBeInTheDocument();
    await waitFor(() => expect(drawn()).toContain("Hall"));
    expect(server.bodies[post]).toEqual([{ parent_id: testHome.id, name: "Hall" }]);
    expect(field()).toHaveValue("");
    expect(field()).toHaveFocus();
    expect(state.places).toContainEqual(hall);
  });

  test.each([
    ["place_name_taken", "Home already has a place with that name."],
    ["too_many_places", "The house cannot hold more than 2,000 places. Delete one to make space."],
  ])("a refusal of %s is a plain note, and the text stays", async (code, note) => {
    const { user } = await open("/things", () => ({ [post]: () => error(409, code) }));
    await listed();
    await user.type(field(), "Kitchen{Enter}");
    expect(await screen.findByText(note)).toBeVisible();
    expect(field()).toHaveValue("Kitchen");
  });

  test("a blank name is refused without asking the server", async () => {
    const { user } = await open("/things");
    await listed();
    await user.type(field(), "   {Enter}");
    expect(screen.getByText(/A place needs a name/)).toBeVisible();
    expect(count(post)).toBe(0);
  });

  test("offline, it is attempted at once and fails into the note", async () => {
    const { user } = await open("/things", () => ({ [post]: () => Promise.reject(new TypeError("offline")) }));
    await listed();
    onlineManager.setOnline(false);
    try {
      await user.type(field(), "Hall{Enter}");
      expect(await screen.findByText("That did not work. Try again in a moment.")).toBeVisible();
    } finally {
      onlineManager.setOnline(true);
    }
  });
});

describe("ordering", () => {
  const rooms = `PUT /api/v1/places/${testHome.id}/order`;
  const sorted = (state: State, ids: string[], parent: string) => {
    const children = ids.map((wanted) => state.places.find((place) => place.id === wanted)!);
    state.places = [testHome, ...children, ...state.places.filter((p) => p !== testHome && p.parent_id !== parent)];
    return json(200, children);
  };

  test("an arrow key moves a room among its siblings at once, keeps focus, and sends one order", async () => {
    const { user } = await open("/things", (state) => ({
      [rooms]: async (request) =>
        sorted(state, ((await request.json()) as { place_ids: string[] }).place_ids, testHome.id),
    }));
    await listed();
    handle("Kitchen").focus();
    await user.keyboard("{ArrowDown}");
    expect(drawn()).toEqual(["Home", "Garage", "Cupboard", "Shelf", "Kitchen", "Attic"]);
    expect(await screen.findByText("Kitchen, position 2 of 3")).toBeInTheDocument();
    await waitFor(() => expect(handle("Kitchen")).toHaveFocus());
    await user.keyboard("{End}");
    await waitFor(() => expect(count(rooms)).toBe(1));
    expect(server.bodies[rooms]).toEqual([{ place_ids: [garage.id, attic.id, kitchen.id] }]);
  });

  test("a waiting order is sent when the screen is left", async () => {
    const { user } = await open("/things", (state) => ({
      [rooms]: async (request) =>
        sorted(state, ((await request.json()) as { place_ids: string[] }).place_ids, testHome.id),
    }));
    await listed();
    handle("Attic").focus();
    await user.keyboard("{Home}");
    await user.click(screen.getByRole("link", { name: "Now" }));
    await waitFor(() => expect(count(rooms)).toBe(1));
  });

  test("a refused order puts the server's one back with a plain note; the entry is never written by hand", async () => {
    const { user, client } = await open("/things", () => ({ [rooms]: () => error(409, "places_changed") }));
    await listed();
    handle("Kitchen").focus();
    await user.keyboard("{ArrowDown}");
    expect(
      await screen.findByText("The places were changed by someone else, so the list is shown as it is now."),
    ).toBeVisible();
    await waitFor(() => expect(drawn()).toEqual(house.map((place) => place.name)));
    expect(client.getQueryData(placeKeys.list)).toEqual(house);
  });
});
