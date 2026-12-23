import { act, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { onlineManager } from "@tanstack/react-query";
import type { components } from "../../api/gen/schema";
import { FakeWebSocket } from "../../test/fakeWebSocket";
import { placeKeys } from "../../places/queries";
import { json, mockSession, renderApp, sam, testHome } from "../../test/server";

type Place = components["schemas"]["Place"];

const id = (n: number) => `0198b000-0000-7000-8000-00000000000${n}`;
const kitchen: Place = { id: id(1), name: "Kitchen", parent_id: testHome.id };
const garage: Place = { id: id(2), name: "Garage", parent_id: testHome.id };
const cupboard: Place = { id: id(3), name: "Cupboard", parent_id: garage.id };
const shelf: Place = { id: id(4), name: "Shelf", parent_id: cupboard.id };
const house = [testHome, kitchen, garage, cupboard, shelf];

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
async function open(place: Place, extra: (state: State) => Handlers = () => ({}), places: Place[] = house) {
  const state: State = { places: [...places] };
  server = mockSession(sam, { "GET /api/v1/places": () => json(200, state.places), ...extra(state) });
  const user = userEvent.setup();
  const view = renderApp(`/things/${place.id}`);
  await screen.findByRole("heading", { level: 1, name: place.name });
  const signal = () => {
    const socket = FakeWebSocket.all[0]!;
    act(() => socket.open());
    act(() => socket.receive({ type: "places.changed" }));
  };
  return { user, state, signal, ...view };
}
const key = (name: string) => screen.getByRole("button", { name });
const dialog = () => screen.getByRole("dialog");

test("it shows the path, the kind, the places inside and its keys", async () => {
  await open(cupboard);
  const path = screen.getByRole("navigation", { name: "Path" });
  expect(
    within(path)
      .getAllByRole("link")
      .map((link) => link.textContent),
  ).toEqual(["Things", "Home", "Garage"]);
  expect(screen.getByText("Place")).toBeVisible();
  expect(screen.getByRole("link", { name: "Shelf" })).toBeVisible();
  expect(screen.getByRole("button", { name: "Delete place" })).toBeVisible();
});

test("Home can be renamed, and has no Move or Delete", async () => {
  await open(testHome);
  expect(screen.getByRole("button", { name: "Rename" })).toBeVisible();
  expect(screen.queryByRole("button", { name: "Move" })).toBeNull();
  expect(screen.queryByRole("button", { name: "Delete place" })).toBeNull();
});

test("the tenth place of a path offers no add, and says why", async () => {
  const chain: Place[] = [testHome];
  for (let n = 1; n < 10; n += 1) chain.push({ id: `deep-${n}`, name: `L${n}`, parent_id: chain[n - 1]!.id });
  await open(chain[9]!, undefined, chain);
  expect(screen.getByText(/A path holds 10 places/)).toBeVisible();
  expect(screen.queryByLabelText("Add a place inside")).toBeNull();
});

test("adding a place inside sends the parent", async () => {
  const post = "POST /api/v1/places";
  const box = { id: id(9), name: "Box", parent_id: shelf.id };
  const { user } = await open(shelf, (state) => ({
    [post]: () => {
      state.places = [...state.places, box];
      return json(201, box);
    },
  }));
  await user.type(screen.getByLabelText("Add a place inside"), "Box{Enter}");
  expect(await screen.findByRole("link", { name: "Box" })).toBeVisible();
  expect(server.bodies[post]).toEqual([{ parent_id: shelf.id, name: "Box" }]);
});

describe("renaming", () => {
  const patch = `PATCH /api/v1/places/${cupboard.id}`;

  test("Save pressed twice sends one request; the form closes and focus returns to Rename", async () => {
    const answer = held(() => json(200, { ...cupboard, name: "Locker" }));
    const { user } = await open(cupboard, (state) => ({
      [patch]: async () => {
        const response = await answer.handler();
        state.places = state.places.map((p) => (p.id === cupboard.id ? { ...p, name: "Locker" } : p));
        return response;
      },
    }));
    await user.click(key("Rename"));
    const field = screen.getByLabelText("Name");
    expect(field).toHaveFocus();
    await user.clear(field);
    await user.type(field, "Locker");
    pressTwice(key("Save"));
    answer.release();
    expect(await screen.findByRole("heading", { level: 1, name: "Locker" })).toBeVisible();
    await waitFor(() => expect(key("Rename")).toHaveFocus());
    expect(count(patch)).toBe(1);
  });

  test("a taken name is a plain note naming the parent; a live change keeps what was typed; Escape closes", async () => {
    const { user, state, signal } = await open(cupboard, () => ({ [patch]: () => error(409, "place_name_taken") }));
    await user.click(key("Rename"));
    await user.clear(screen.getByLabelText("Name"));
    await user.type(screen.getByLabelText("Name"), "Bench{Enter}");
    expect(await screen.findByText("Garage already has a place with that name.")).toBeVisible();
    state.places = house.map((p) => (p.id === cupboard.id ? { ...p, name: "Elsewhere" } : p));
    signal();
    await waitFor(() => expect(screen.getByRole("link", { name: "Shelf" })).toBeVisible());
    expect(screen.getByLabelText("Name")).toHaveValue("Bench");
    await user.keyboard("{Escape}");
    expect(screen.queryByLabelText("Name")).toBeNull();
    expect(key("Rename")).toHaveFocus();
  });
});

describe("moving", () => {
  const put = `PUT /api/v1/places/${cupboard.id}/parent`;
  const moveKey = () => key("Move");
  const confirm = () => within(dialog()).getByRole("button", { name: "Move here" });

  test("starts at the parent with focus on the path, goes one level at a time, and sends once", async () => {
    const answer = held(() => json(200, { ...cupboard, parent_id: kitchen.id }));
    const { user } = await open(cupboard, () => ({ [put]: answer.handler }));
    await user.click(moveKey());
    expect(within(dialog()).getByRole("button", { name: "Garage" })).toHaveFocus();
    expect(within(dialog()).getByText("Can't move here")).toBeVisible(); // itself
    await user.click(within(dialog()).getByRole("button", { name: "Home" }));
    await user.click(within(dialog()).getByRole("button", { name: /Kitchen/ }));
    expect(within(dialog()).getByRole("button", { name: "Kitchen" })).toHaveFocus();
    pressTwice(confirm());
    answer.release();
    expect(await screen.findByText("Cupboard moved to Kitchen.")).toBeInTheDocument();
    expect(screen.queryByRole("dialog")).toBeNull();
    expect(server.bodies[put]).toEqual([{ parent_id: kitchen.id }]);
  });

  test("the current parent closes without a request", async () => {
    const { user } = await open(cupboard);
    await user.click(moveKey());
    await user.click(confirm());
    expect(screen.queryByRole("dialog")).toBeNull();
    expect(count(put)).toBe(0);
  });

  test("a place inside itself, and a taken name, are refused before asking", async () => {
    const twin = { id: id(8), name: "cupboard", parent_id: kitchen.id };
    const { user } = await open(cupboard, undefined, [...house, twin]);
    await user.click(moveKey());
    await user.click(within(dialog()).getByRole("button", { name: /Cupboard/ }));
    expect(within(dialog()).getByText("A place can't go inside itself.")).toBeVisible();
    expect(confirm()).toHaveAttribute("aria-disabled", "true");
    await user.click(within(dialog()).getByRole("button", { name: "Home" }));
    await user.click(within(dialog()).getByRole("button", { name: /Kitchen/ }));
    expect(within(dialog()).getByText("Kitchen already has a place called Cupboard. Rename one first.")).toBeVisible();
    await user.click(confirm());
    expect(count(put)).toBe(0);
  });

  test("a path that would be too long is refused", async () => {
    const chain: Place[] = [testHome];
    for (let n = 1; n < 9; n += 1) chain.push({ id: `deep-${n}`, name: `L${n}`, parent_id: chain[n - 1]!.id });
    const { user } = await open(cupboard, undefined, [...house, ...chain.slice(1)]);
    await user.click(moveKey());
    await user.type(within(dialog()).getByLabelText("Find a place"), "L8");
    await user.click(within(dialog()).getByRole("button", { name: /L8/ }));
    expect(within(dialog()).getByText("That would make a path longer than 10 places.")).toBeVisible();
  });

  test("the search ignores case and forgives a typing mistake, and shows the path", async () => {
    const { user } = await open(cupboard);
    await user.click(moveKey());
    await user.type(within(dialog()).getByLabelText("Find a place"), "kitchne");
    expect(within(dialog()).getByRole("button", { name: /Home › Kitchen/ })).toBeVisible();
  });

  test("Escape in the search clears what was typed first, and closes the picker only when it is empty", async () => {
    const { user } = await open(cupboard);
    await user.click(moveKey());
    const search = within(dialog()).getByLabelText("Find a place");
    await user.type(search, "kit{Escape}");
    expect(dialog()).toBeVisible();
    expect(search).toHaveValue("");
    await user.keyboard("{Escape}");
    expect(screen.queryByRole("dialog")).toBeNull();
  });

  test("the path is written with › in the chosen line and the results", async () => {
    const { user } = await open(cupboard);
    await user.click(moveKey());
    expect(within(dialog()).getByText("Home › Garage")).toBeVisible();
    await user.type(within(dialog()).getByLabelText("Find a place"), "kitchen");
    expect(within(dialog()).getByRole("button", { name: /Home › Kitchen/ })).toBeVisible();
  });

  test("a level deleted elsewhere falls back to the nearest place still there, not to Home", async () => {
    const put = `PUT /api/v1/places/${kitchen.id}/parent`;
    const { user, state, signal } = await open(kitchen, () => ({ [put]: () => json(200, kitchen) }));
    await user.click(moveKey());
    await user.click(within(dialog()).getByRole("button", { name: /Garage/ }));
    await user.click(within(dialog()).getByRole("button", { name: /Cupboard/ }));
    state.places = [testHome, kitchen, garage, { ...shelf, parent_id: garage.id }];
    signal();
    await waitFor(() => expect(within(dialog()).queryByRole("button", { name: "Cupboard" })).toBeNull());
    expect(within(dialog()).getByText("Home › Garage")).toBeVisible();
    await user.click(confirm());
    await waitFor(() => expect(server.bodies[put]).toEqual([{ parent_id: garage.id }]));
  });

  test("a refusal from the server stays in the dialog as a plain note", async () => {
    const { user } = await open(cupboard, () => ({ [put]: () => error(409, "place_too_deep") }));
    await user.click(moveKey());
    await user.click(within(dialog()).getByRole("button", { name: "Home" }));
    await user.click(confirm());
    expect(await within(dialog()).findByText("That would make a path longer than 10 places.")).toBeVisible();
  });
});

describe("deleting", () => {
  const del = `DELETE /api/v1/places/${cupboard.id}`;
  const gone = () => new Response(null, { status: 204 });
  const confirm = () => within(dialog()).getByRole("button", { name: "Delete place" });

  test("asks, naming the place and what moves up; Keep it sends nothing", async () => {
    const { user } = await open(cupboard);
    await user.click(key("Delete place"));
    expect(screen.getByRole("dialog", { name: "Delete Cupboard?" })).toBeVisible();
    expect(dialog()).toHaveTextContent("The places inside it, its things and its tasks move up to Garage.");
    await user.click(within(dialog()).getByRole("button", { name: "Keep it" }));
    expect(screen.queryByRole("dialog")).toBeNull();
    expect(count(del)).toBe(0);
    expect(key("Delete place")).toHaveFocus();
  });

  test("a room's dialog says its tasks are left without a room", async () => {
    const { user } = await open(kitchen);
    await user.click(key("Delete place"));
    expect(dialog()).toHaveTextContent("Its tasks keep going, just without a room.");
  });

  test("two presses send one request and the page goes up a level, even when the live signal comes first", async () => {
    const answer = held(gone);
    const { user, state, signal, location } = await open(cupboard, () => ({ [del]: answer.handler }));
    await user.click(key("Delete place"));
    pressTwice(confirm());
    state.places = [testHome, kitchen, garage, { ...shelf, parent_id: garage.id }];
    signal();
    await waitFor(() => expect(count("GET /api/v1/places")).toBe(2));
    expect(dialog()).toBeVisible();
    answer.release();
    expect(await screen.findByRole("heading", { level: 1, name: "Garage" })).toBeVisible();
    expect(location()).toBe(`/things/${garage.id}`);
    expect(await screen.findByText("Cupboard deleted.")).toBeInTheDocument();
    expect(count(del)).toBe(1);
  });

  test("a name that would meet itself one level up is refused with a note naming it, and nothing is sent", async () => {
    const twin = { id: id(8), name: "shelf", parent_id: garage.id };
    const { user } = await open(cupboard, undefined, [...house, twin]);
    await user.click(key("Delete place"));
    expect(screen.queryByRole("dialog")).toBeNull();
    expect(screen.getByText(/Garage already has a place called Shelf/)).toBeVisible();
  });

  test("the same refusal from the server closes the dialog into the note", async () => {
    const { user } = await open(cupboard, () => ({ [del]: () => error(409, "moved_up_name_taken") }));
    await user.click(key("Delete place"));
    await user.click(confirm());
    expect(await screen.findByText(/Can't delete Cupboard yet/)).toBeVisible();
    expect(screen.queryByRole("dialog")).toBeNull();
  });

  test("another failure keeps the dialog open with a plain note", async () => {
    const { user } = await open(cupboard, () => ({ [del]: () => error(503, "unavailable") }));
    await user.click(key("Delete place"));
    await user.click(confirm());
    expect(await within(dialog()).findByText("That did not work. Try again in a moment.")).toBeVisible();
  });
});

test("a place deleted elsewhere says so, with a way back to Things", async () => {
  const { state, signal } = await open(cupboard);
  state.places = [testHome, kitchen, garage];
  signal();
  expect(await screen.findByRole("heading", { level: 1, name: "This place isn't here any more." })).toBeVisible();
  expect(screen.getByRole("link", { name: "Back to Things" })).toHaveAttribute("href", "/things");
});

describe("renaming, the rest", () => {
  const patch = `PATCH /api/v1/places/${cupboard.id}`;
  const composed = "\u00e9";
  const decomposed = "e\u0301";
  async function rename(extra: (state: State) => Handlers = () => ({})) {
    const opened = await open(cupboard, extra);
    await opened.user.click(key("Rename"));
    const field = screen.getByLabelText("Name");
    await opened.user.clear(field);
    return { ...opened, field };
  }

  test("the field opens with the name selected; the same name, and Cancel, close without a request", async () => {
    const { user } = await open(cupboard);
    await user.click(key("Rename"));
    const field = screen.getByLabelText("Name") as HTMLInputElement;
    expect([field.selectionStart, field.selectionEnd]).toEqual([0, "Cupboard".length]);
    await user.click(key("Save"));
    expect(key("Rename")).toHaveFocus();
    await user.click(key("Rename"));
    await user.type(screen.getByLabelText("Name"), " extra");
    await user.click(key("Cancel"));
    expect(key("Rename")).toHaveFocus();
    expect(count(patch)).toBe(0);
  });

  test("40 accented letters, composed or not, are sent; 41 are not", async () => {
    const { user, field } = await rename(() => ({ [patch]: () => json(200, cupboard) }));
    await user.paste(decomposed.repeat(41));
    await user.click(key("Save"));
    expect(screen.getByText(/up to 40/)).toBeInTheDocument();
    expect(field).toHaveFocus();
    expect(count(patch)).toBe(0);
    await user.clear(field);
    await user.paste(`  ${decomposed.repeat(40)} `);
    await user.click(key("Save"));
    await waitFor(() => expect(server.bodies[patch]).toEqual([{ name: composed.repeat(40) }]));
  });

  test("while the name is being saved the form is busy and cannot be closed", async () => {
    const answer = held(() => json(200, { ...cupboard, name: "Locker" }));
    const { user, field } = await rename(() => ({ [patch]: answer.handler }));
    await user.type(field, "Locker{Enter}");
    await waitFor(() => expect(count(patch)).toBe(1));
    for (const control of [field, key("Save"), key("Cancel")]) expect(control).toHaveAttribute("aria-disabled", "true");
    expect(field).toHaveAttribute("readonly");
    await user.type(field, "x{Enter}{Escape}");
    await user.click(key("Cancel"));
    expect(screen.getByLabelText("Name")).toHaveValue("Locker");
    answer.release();
    expect(await screen.findByText("Renamed to Locker.")).toBeInTheDocument();
    expect(count(patch)).toBe(1);
  });

  test("a refused name is a note tied to the text that was sent, which stays usable", async () => {
    const answer = held(() => error(422, "invalid_name"));
    const { user, field } = await rename(() => ({ [patch]: answer.handler }));
    await user.type(field, "Shed{Enter}");
    await user.type(field, "ette");
    answer.release();
    expect(await screen.findByText(/A place needs a name/)).toBeInTheDocument();
    expect(field).toHaveValue("Shed");
    expect(field).toBeInvalid();
    expect(field).toHaveAccessibleDescription(/A place needs a name/);
    expect(field).toHaveFocus();
    expect(field).not.toHaveAttribute("readonly");
  });

  test("renaming a place someone else deleted is not an error", async () => {
    const { user, field, state } = await rename(() => ({ [patch]: () => error(404, "place_not_found") }));
    state.places = [testHome, kitchen, garage];
    await user.type(field, "x{Enter}");
    expect(await screen.findByRole("heading", { name: "This place isn't here any more." })).toBeVisible();
    expect(screen.queryByText("That did not work. Try again in a moment.")).toBeNull();
  });

  test("a late answer does not bring an older name back over a newer one that was read", async () => {
    const answer = held(() => json(200, { ...cupboard, name: "Workshop" }));
    let down = false;
    const { user, field, state, signal, client } = await rename((state) => ({
      "GET /api/v1/places": () => (down ? error(500, "unavailable") : json(200, state.places)),
      [patch]: answer.handler,
    }));
    await user.type(field, "Workshop{Enter}");
    state.places = house.map((p) => (p.id === cupboard.id ? { ...p, name: "Shed" } : p));
    signal();
    await waitFor(() => expect(client.getQueryState(placeKeys.list)?.dataUpdateCount).toBe(2));
    down = true;
    answer.release();
    expect(await screen.findByRole("heading", { level: 1, name: "Shed" })).toBeVisible();
    await waitFor(() => expect(count("GET /api/v1/places")).toBe(3));
    expect(screen.getByRole("heading", { level: 1 })).toHaveTextContent("Shed");
  });

  test("offline, it is attempted at once and fails into the note, keeping the text", async () => {
    const { user, field } = await rename(() => ({ [patch]: () => Promise.reject(new TypeError("offline")) }));
    await user.type(field, "Shed");
    act(() => onlineManager.setOnline(false));
    try {
      await user.keyboard("{Enter}");
      expect(await screen.findByText("That did not work. Try again in a moment.")).toBeInTheDocument();
      expect(field).toHaveValue("Shed");
      expect(field).not.toHaveAttribute("readonly");
    } finally {
      onlineManager.setOnline(true);
    }
  });
});

describe("deleting, the rest", () => {
  const del = `DELETE /api/v1/places/${cupboard.id}`;
  const confirm = () => within(dialog()).getByRole("button", { name: "Delete place" });
  const keep = () => within(dialog()).getByRole("button", { name: "Keep it" });
  async function ask(extra: (state: State) => Handlers = () => ({})) {
    const opened = await open(cupboard, extra);
    await opened.user.click(key("Delete place"));
    return opened;
  }

  test("focus starts on Keep it", async () => {
    await ask();
    expect(keep()).toHaveFocus();
  });

  test("while the delete is on its way the dialog stays, busy", async () => {
    const answer = held(() => new Response(null, { status: 204 }));
    const { user } = await ask(() => ({ [del]: answer.handler }));
    await user.click(confirm());
    await waitFor(() => expect(count(del)).toBe(1));
    expect(keep()).toHaveAttribute("aria-disabled", "true");
    expect(confirm()).toHaveAttribute("aria-disabled", "true");
    await user.click(keep());
    await user.keyboard("{Escape}");
    await user.click(confirm());
    expect(dialog()).toBeVisible();
    expect(count(del)).toBe(1);
    answer.release();
    expect(await screen.findByRole("heading", { level: 1, name: "Garage" })).toBeVisible();
  });

  test("it is over when the server has answered, while the list is still being read", async () => {
    const reread = held(() => json(200, house));
    let reads = 0;
    const { user } = await ask((state) => ({
      "GET /api/v1/places": () => ((reads += 1) === 1 ? json(200, state.places) : reread.handler()),
      [del]: () => new Response(null, { status: 204 }),
    }));
    await user.click(confirm());
    expect(await screen.findByRole("heading", { level: 1, name: "Garage" })).toBeVisible();
    expect(screen.queryByRole("dialog")).toBeNull();
    reread.release();
  });

  test("a place someone else already deleted is not an error", async () => {
    const { user } = await ask(() => ({ [del]: () => error(404, "place_not_found") }));
    await user.click(confirm());
    expect(await screen.findByRole("heading", { level: 1, name: "Garage" })).toBeVisible();
    expect(screen.queryByRole("dialog")).toBeNull();
  });

  test("the dialog closes by itself when its place was deleted elsewhere, and focus goes to the way back", async () => {
    const { state, signal } = await ask();
    state.places = [testHome, kitchen, garage];
    signal();
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
    await waitFor(() => expect(screen.getByRole("link", { name: "Back to Things" })).toHaveFocus());
    expect(count(del)).toBe(0);
  });

  test("a failure is said in a polite status that was there before it", async () => {
    const { user } = await ask(() => ({ [del]: () => error(500, "unavailable") }));
    const status = within(dialog()).getByRole("status");
    expect(status).toHaveAttribute("aria-live", "polite");
    expect(status).toBeEmptyDOMElement();
    await user.click(confirm());
    expect(await within(status).findByText("That did not work. Try again in a moment.")).toBeInTheDocument();
  });

  test("offline, it is attempted at once and fails into the note, leaving the dialog usable", async () => {
    const { user } = await ask(() => ({ [del]: () => Promise.reject(new TypeError("offline")) }));
    act(() => onlineManager.setOnline(false));
    try {
      await user.click(confirm());
      expect(await screen.findByText("That did not work. Try again in a moment.")).toBeInTheDocument();
      expect(count(del)).toBe(1);
      expect(keep()).not.toHaveAttribute("aria-disabled");
      await user.keyboard("{Escape}");
      expect(screen.queryByRole("dialog")).toBeNull();
    } finally {
      onlineManager.setOnline(true);
    }
  });
});

test("a child taken away elsewhere while its handle has focus hands focus to the next one", async () => {
  const box = { id: id(9), name: "Box", parent_id: cupboard.id };
  const { state, signal } = await open(cupboard, undefined, [...house, box]);
  screen.getByRole("button", { name: "Move Shelf" }).focus();
  state.places = [...house.filter((p) => p.id !== shelf.id), box];
  signal();
  await waitFor(() => expect(screen.getByRole("button", { name: "Move Box" })).toHaveFocus());
});
