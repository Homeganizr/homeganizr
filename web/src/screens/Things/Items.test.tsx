import { act, fireEvent, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { components } from "../../api/gen/schema";
import { FakeWebSocket } from "../../test/fakeWebSocket";
import { json, mockSession, renderApp, sam, testHome } from "../../test/server";

type Item = components["schemas"]["Item"];

const id = (n: number) => `0198b000-0000-7000-8000-00000000000${n}`;
const garage = { id: id(2), name: "Garage", parent_id: testHome.id };
const kitchen = { id: id(1), name: "Kitchen", parent_id: testHome.id };
const house = [testHome, kitchen, garage];
const bulbs: Item = { id: id(5), place_id: garage.id, name: "Bulbs", quantity: 2, minimum: 4 };
const drill: Item = { id: id(6), place_id: garage.id, name: "Drill", notes: "Charger too.", expires_on: "2999-03-02" };

const list = `GET /api/v1/places/${garage.id}/items`;
const counts = `POST /api/v1/items/${bulbs.id}/quantity-changes`;
const patch = `PATCH /api/v1/items/${drill.id}`;
const error = (status: number, code: string, message = "Server words.") => json(status, { code, message });

let server: ReturnType<typeof mockSession>;
beforeEach(() => FakeWebSocket.all.splice(0));
afterEach(() => server.restore());

const count = (key: string) => server.requests.filter((request) => request === key).length;
const pressTwice = (element: HTMLElement) =>
  act(() => {
    element.click();
    element.click();
  });
function held(answer: () => Response) {
  let release: () => void = () => undefined;
  const wait = new Promise<void>((resolve) => (release = resolve));
  return { release, handler: async () => (await wait, answer()) };
}

type Handlers = NonNullable<Parameters<typeof mockSession>[1]>;
type State = { items: Item[] };
async function open(path: string, extra: (state: State) => Handlers = () => ({})) {
  const state: State = { items: [bulbs, drill] };
  server = mockSession(sam, {
    "GET /api/v1/places": () => json(200, house),
    [list]: () => json(200, { items: state.items }),
    [`GET /api/v1/items/${drill.id}`]: () =>
      json(
        200,
        state.items.find((item) => item.id === drill.id),
      ),
    ...extra(state),
  });
  const user = userEvent.setup();
  const view = renderApp(path);
  const signal = (type: "items.changed" | "places.changed") => {
    const socket = FakeWebSocket.all[0]!;
    act(() => socket.open());
    act(() => socket.receive({ type }));
  };
  return { user, state, signal, ...view };
}
const button = (name: string) => screen.getByRole("button", { name });
const quantity = () => within(screen.getByRole("group", { name: "Quantity of Bulbs" })).getByText(/^\d+$/);
const place = `/things/${garage.id}`;

describe("counting", () => {
  const stored = (state: State, value: number) => {
    state.items = state.items.map((item) => (item.id === bulbs.id ? { ...item, quantity: value } : item));
    return json(200, { ...bulbs, quantity: value });
  };

  test("a row shows the count and the expiry date, and only a counted item has keys", async () => {
    await open(place);
    expect(await screen.findByText("Keep at least 4")).toBeVisible();
    expect(screen.getByText(/^Expires Sat 2 Mar 2999$/)).toBeVisible();
    expect(quantity()).toHaveTextContent("2");
    expect(screen.queryByRole("group", { name: "Quantity of Drill" })).toBeNull();
  });

  test("a run of presses shows at once and is sent as one request", async () => {
    await open(place, (state) => ({ [counts]: () => stored(state, 4) }));
    await screen.findByRole("group", { name: "Quantity of Bulbs" });
    pressTwice(button("One more Bulbs"));
    pressTwice(button("One more Bulbs"));
    pressTwice(button("One fewer Bulbs"));
    expect(quantity()).toHaveTextContent("4");
    expect(count(counts)).toBe(0);
    await waitFor(() => expect(count(counts)).toBe(1), { timeout: 2000 });
    expect(server.bodies[counts]).toEqual([{ delta: 2 }]);
    await waitFor(() => expect(count(list)).toBe(2));
    expect(quantity()).toHaveTextContent("4");
  });

  test("a read that already holds the change while it is on its way does not count it twice", async () => {
    const answer = held(() => json(200, { ...bulbs, quantity: 3 }));
    const { state, signal } = await open(place, () => ({ [counts]: () => answer.handler() }));
    await screen.findByRole("group", { name: "Quantity of Bulbs" });
    act(() => button("One more Bulbs").click());
    await waitFor(() => expect(count(counts)).toBe(1), { timeout: 2000 });
    state.items = [{ ...bulbs, quantity: 3 }, drill];
    signal("items.changed");
    await waitFor(() => expect(count(list)).toBe(2));
    expect(quantity()).toHaveTextContent("3");
    act(() => answer.release());
    await waitFor(() => expect(count(list)).toBe(3));
    expect(quantity()).toHaveTextContent("3");
  });

  test("presses made while a run is on its way follow in one more request", async () => {
    const first = held(() => json(200, { ...bulbs, quantity: 3 }));
    let sent = 0;
    await open(place, (state) => ({
      [counts]: async () => {
        sent += 1;
        if (sent > 1) return stored(state, 5);
        await first.handler();
        return stored(state, 3);
      },
    }));
    await screen.findByRole("group", { name: "Quantity of Bulbs" });
    act(() => button("One more Bulbs").click());
    await waitFor(() => expect(count(counts)).toBe(1), { timeout: 2000 });
    pressTwice(button("One more Bulbs"));
    expect(quantity()).toHaveTextContent("5");
    act(() => first.release());
    await waitFor(() => expect(server.bodies[counts]).toEqual([{ delta: 1 }, { delta: 2 }]), { timeout: 2000 });
    expect(quantity()).toHaveTextContent("5");
  });

  test("a refused run is said plainly, the count is read again and nothing is resent", async () => {
    await open(place, (state) => ({
      [counts]: () => {
        state.items = state.items.map((item) => (item.id === bulbs.id ? { ...item, quantity: 0 } : item));
        return error(409, "quantity_out_of_range");
      },
    }));
    await screen.findByRole("group", { name: "Quantity of Bulbs" });
    act(() => button("One fewer Bulbs").click());
    expect(await screen.findByText(/Bulbs was not counted/, undefined, { timeout: 2000 })).toBeVisible();
    await waitFor(() => expect(quantity()).toHaveTextContent("0"));
    expect(button("One fewer Bulbs")).toHaveAttribute("aria-disabled", "true");
    act(() => button("One fewer Bulbs").click());
    await new Promise((resolve) => setTimeout(resolve, 900));
    expect(count(counts)).toBe(1);
  });

  test("leaving the screen sends what is pending at once", async () => {
    const { navigate } = await open(place, (state) => ({ [counts]: () => stored(state, 3) }));
    await screen.findByRole("group", { name: "Quantity of Bulbs" });
    act(() => button("One more Bulbs").click());
    act(() => navigate("/now"));
    await waitFor(() => expect(count(counts)).toBe(1), { timeout: 300 });
  });

  test("a held Enter is one run, sent after the key is released", async () => {
    await open(place, (state) => ({ [counts]: () => stored(state, 5) }));
    await screen.findByRole("group", { name: "Quantity of Bulbs" });
    const more = button("One more Bulbs");
    act(() => more.click());
    fireEvent.keyDown(more, { key: "Enter", repeat: true });
    act(() => more.click());
    act(() => more.click());
    await new Promise((resolve) => setTimeout(resolve, 900));
    expect(count(counts)).toBe(0);
    fireEvent.keyUp(more, { key: "Enter" });
    await waitFor(() => expect(server.bodies[counts]).toEqual([{ delta: 3 }]), { timeout: 2000 });
  });
});

describe("live", () => {
  test.each(["items.changed", "places.changed"] as const)("%s reads the items again", async (type) => {
    const { state, signal } = await open(place);
    expect(await screen.findByRole("link", { name: "Drill" })).toBeVisible();
    state.items = [bulbs];
    signal(type);
    await waitFor(() => expect(screen.queryByRole("link", { name: "Drill" })).toBeNull());
  });
});

describe("an item", () => {
  test("is added with what was typed, and Save pressed twice sends one request", async () => {
    const post = "POST /api/v1/items";
    const saw: Item = { id: id(9), place_id: garage.id, name: "Saw", quantity: 1 };
    const answer = held(() => json(201, saw));
    const { user, location } = await open(`/things/items/new?place=${garage.id}`, (state) => ({
      [post]: async () => {
        const response = await answer.handler();
        state.items = [...state.items, saw];
        return response;
      },
    }));
    await user.type(await screen.findByLabelText("Name"), " Saw ");
    await user.type(screen.getByLabelText("Quantity"), "1");
    pressTwice(button("Save"));
    act(() => answer.release());
    const row = await screen.findByRole("link", { name: "Saw" });
    await waitFor(() => expect(row).toHaveFocus());
    expect(location()).toBe(`${place}?mark=${saw.id}`);
    expect(server.bodies[post]).toEqual([{ place_id: garage.id, name: "Saw", quantity: 1 }]);
  });

  test("a missing name or a wrong number is said on the page and nothing is sent", async () => {
    const { user } = await open(`/things/items/new?place=${garage.id}`);
    await screen.findByLabelText("Name");
    await user.click(button("Save"));
    expect(screen.getByText(/An item needs a name/)).toBeVisible();
    await user.type(screen.getByLabelText("Name"), "Saw");
    await user.type(screen.getByLabelText("Quantity"), "1.5");
    await user.click(button("Save"));
    expect(screen.getByText(/Enter a whole number/)).toBeVisible();
    expect(screen.getByLabelText("Quantity")).toHaveFocus();
  });

  test("a note with no field is brought into view, clear of the pinned keys", async () => {
    const scrolled = vi.fn();
    Element.prototype.scrollIntoView = scrolled;
    try {
      const { user } = await open(`/things/items/new?place=${garage.id}`, () => ({
        "POST /api/v1/items": () => error(500, "internal"),
      }));
      await user.type(await screen.findByLabelText("Name"), "Saw{Enter}");
      const note = await screen.findByText(/That did not work/);
      expect(scrolled.mock.contexts).toContain(note);
    } finally {
      Reflect.deleteProperty(Element.prototype, "scrollIntoView");
    }
  });

  test("the server's words are shown when it refuses", async () => {
    const { user } = await open(`/things/items/new?place=${garage.id}`, () => ({
      "POST /api/v1/items": () => error(409, "too_many_items", "The house is full."),
    }));
    await user.type(await screen.findByLabelText("Name"), "Saw{Enter}");
    expect(await screen.findByText("The house is full.")).toBeVisible();
  });

  test("an edit sends only what changed, and clears with the contract's flags", async () => {
    const { user } = await open(`/things/items/${drill.id}`, () => ({
      [patch]: () => json(200, drill),
    }));
    await user.clear(await screen.findByLabelText("Notes"));
    fireEvent.change(screen.getByLabelText("Expiry date"), { target: { value: "" } });
    pressTwice(button("Save"));
    await waitFor(() => expect(server.bodies[patch]).toEqual([{ notes: "", no_expiry: true }]));
    expect(count(patch)).toBe(1);
  });

  test("a change made elsewhere shows in a field not typed in, and is not sent back", async () => {
    const { user, state, signal } = await open(`/things/items/${drill.id}`, () => ({
      [patch]: () => json(200, drill),
    }));
    await user.type(await screen.findByLabelText("Name"), " 2");
    state.items = [{ ...drill, notes: "Changed." }];
    signal("items.changed");
    await waitFor(() => expect(screen.getByLabelText("Notes")).toHaveValue("Changed."));
    expect(screen.getByLabelText("Name")).toHaveValue("Drill 2");
    await user.click(button("Save"));
    await waitFor(() => expect(server.bodies[patch]).toEqual([{ name: "Drill 2" }]));
  });

  test("Move here moves it at once, with one request", async () => {
    const put = `PUT /api/v1/items/${drill.id}/place`;
    const { user } = await open(`/things/items/${drill.id}`, (state) => ({
      [put]: () => {
        const moved = { ...drill, place_id: kitchen.id };
        state.items = [moved];
        return json(200, moved);
      },
    }));
    await user.click(await screen.findByRole("button", { name: "Move to another place" }));
    const dialog = screen.getByRole("dialog", { name: "Move Drill" });
    await user.click(within(dialog).getByRole("button", { name: "Home" }));
    await user.click(within(dialog).getByRole("button", { name: "Kitchen" }));
    pressTwice(within(dialog).getByRole("button", { name: "Move here" }));
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
    expect(server.bodies[put]).toEqual([{ place_id: kitchen.id }]);
    expect(screen.getByText("Kitchen").parentElement).toHaveTextContent("HomeKitchen");
  });

  test("is deleted after confirmation, once, and the member goes back to its place", async () => {
    const del = `DELETE /api/v1/items/${drill.id}`;
    const { user, location } = await open(`/things/items/${drill.id}`, (state) => ({
      [del]: () => {
        state.items = [bulbs];
        return new Response(null, { status: 204 });
      },
    }));
    await user.click(await screen.findByRole("button", { name: "Delete item" }));
    const dialog = screen.getByRole("dialog", { name: "Delete Drill?" });
    expect(dialog).toHaveTextContent("It is taken out of Garage and of the search.");
    pressTwice(within(dialog).getByRole("button", { name: "Delete item" }));
    await waitFor(() => expect(location()).toBe(place));
    expect(count(del)).toBe(1);
  });

  test("Save on an item deleted meanwhile says it is gone, though no read has said so yet", async () => {
    const { user } = await open(`/things/items/${drill.id}`, () => ({
      [patch]: () => error(404, "item_not_found"),
    }));
    await user.type(await screen.findByLabelText("Name"), " 2{Enter}");
    expect(await screen.findByRole("heading", { name: "This item isn't here any more." })).toBeVisible();
  });

  test.each(["Quantity", "Keep at least"])("%s over 9999 is kept as typed and refused", async (label) => {
    const { user } = await open(`/things/items/new?place=${garage.id}`);
    await user.type(await screen.findByLabelText("Name"), "Saw");
    await user.type(screen.getByLabelText(label), "12345");
    expect(screen.getByLabelText(label)).toHaveValue("12345");
    await user.click(button("Save"));
    expect(screen.getByText(/Enter a whole number from 0 to 9999/)).toBeVisible();
    expect(count("POST /api/v1/items")).toBe(0);
  });

  test("one deleted elsewhere says it is gone", async () => {
    await open(`/things/items/${drill.id}`, () => ({
      [`GET /api/v1/items/${drill.id}`]: () => error(404, "item_not_found"),
    }));
    expect(await screen.findByRole("heading", { name: "This item isn't here any more." })).toBeVisible();
    // A refusal is not asked again (the app's client would otherwise try for seconds).
    expect(count(`GET /api/v1/items/${drill.id}`)).toBe(1);
  });
});

describe("finding", () => {
  const search = "GET /api/v1/search";
  const found = {
    results: [
      { kind: "item", id: drill.id, name: "Drill", path: [testHome, { id: garage.id, name: "Garage" }] },
      { kind: "place", id: kitchen.id, name: "Kitchen", path: [testHome, { id: kitchen.id, name: "Kitchen" }] },
    ],
    more: true,
  };

  test("waits for typing to stop, shows each path, and opens the place with the item marked", async () => {
    const terms: string[] = [];
    const { user, location } = await open("/things", () => ({
      [search]: (request) => {
        terms.push(new URL(request.url).searchParams.get("q")!);
        return json(200, found);
      },
      [`GET /api/v1/places/${testHome.id}/items`]: () => json(200, { items: [] }),
    }));
    await user.type(await screen.findByRole("searchbox", { name: "Find a thing or a place" }), "drill");
    expect(await screen.findByText("Home › Garage")).toBeVisible();
    expect(terms).toEqual(["drill"]);
    expect(screen.getByText(/More than 50 match/)).toBeVisible();
    expect(screen.queryByRole("heading", { name: "The house" })).toBeNull();
    await user.click(screen.getByRole("link", { name: "Drill" }));
    expect(location()).toBe(`${place}?mark=${drill.id}`);
    const row = await screen.findByRole("link", { name: "Drill" });
    await waitFor(() => expect(row).toHaveFocus());
    expect(screen.getByText("Highlighted")).toBeInTheDocument();
  });

  test("nothing found is said, and Clear the search brings the screen back", async () => {
    const { user } = await open("/things?q=piano", () => ({
      [search]: () => json(200, { results: [], more: false }),
    }));
    expect(await screen.findByText("Nothing by that name")).toBeVisible();
    await user.click(button("Clear the search"));
    expect(screen.getByRole("searchbox")).toHaveFocus();
    expect(screen.getByRole("searchbox")).toHaveValue("");
    expect(await screen.findByRole("heading", { name: "The house" })).toBeVisible();
  });

  test("a refused search is said, and not asked again by itself", async () => {
    await open("/things?q=drill", () => ({ [search]: () => error(429, "too_many_requests") }));
    expect(await screen.findByText(/Too many searches/)).toBeVisible();
    expect(count(search)).toBe(1);
  });
});

test("typing in the middle of Find keeps the caret where it is", async () => {
  server = mockSession(sam, {
    "GET /api/v1/search": () => json(200, { results: [], more: false }),
  });
  const user = userEvent.setup();
  renderApp("/things");
  const field = await screen.findByRole<HTMLInputElement>("searchbox");
  await user.type(field, "dill");
  await user.type(field, "r", { initialSelectionStart: 1, initialSelectionEnd: 1 });
  expect(field).toHaveValue("drill");
  expect(field.selectionStart).toBe(2);
});
