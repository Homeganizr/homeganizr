import { act, fireEvent, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { components } from "../../api/gen/schema";
import { FakeWebSocket } from "../../test/fakeWebSocket";
import { json, mockSession, renderApp, sam, testHome } from "../../test/server";

type Place = components["schemas"]["Place"];
type Item = components["schemas"]["Item"];

const id = (n: number) => `0198b000-0000-7000-8000-00000000000${n}`;
const picture = (n: number) => ({ id: `0198c000-0000-7000-8000-00000000000${n}`, width: 800, height: 600 });
const garage: Place = { id: id(2), name: "Garage", parent_id: testHome.id };
const drill: Item = { id: id(6), place_id: garage.id, name: "Drill" };

const placePut = `PUT /api/v1/places/${garage.id}/picture`;
const placeDelete = `DELETE /api/v1/places/${garage.id}/picture`;
const itemPut = `PUT /api/v1/items/${drill.id}/picture`;
const place = `/things/${garage.id}`;
const jpeg = () => new File(["jpeg bytes"], "shed.jpg", { type: "image/jpeg" });

let server: ReturnType<typeof mockSession>;
beforeEach(() => FakeWebSocket.all.splice(0));
afterEach(() => {
  vi.unstubAllGlobals();
  server.restore();
});

const count = (key: string) => server.requests.filter((request) => request === key).length;
const error = (status: number, code: string) => json(status, { code, message: "Server words." });
const noContent = () => new Response(null, { status: 204 });

type State = { garage: Place; drill: Item };
type Handlers = NonNullable<Parameters<typeof mockSession>[1]>;
function open(path: string, start: Partial<State> = {}, extra: (state: State) => Handlers = () => ({})) {
  const state: State = { garage, drill, ...start };
  server = mockSession(sam, {
    "GET /api/v1/places": () => json(200, [testHome, state.garage]),
    [`GET /api/v1/places/${garage.id}/items`]: () => json(200, { items: [state.drill] }),
    [`GET /api/v1/items/${drill.id}`]: () => json(200, state.drill),
    ...extra(state),
  });
  const user = userEvent.setup();
  renderApp(path);
  return { user, state };
}
const fileInput = (kind = "file") => document.querySelector<HTMLInputElement>(`input[data-picture="${kind}"]`)!;
const image = (name: string) => screen.queryByRole("img", { name: `Picture of ${name}` });
const key = (name: string) => screen.getByRole("button", { name });
function held(answer: () => Response) {
  let release: () => void = () => undefined;
  const wait = new Promise<void>((resolve) => (release = resolve));
  return { release: () => release(), handler: async () => (await wait, answer()) };
}
const stored = (state: State, value: Place["picture"]) => {
  state.garage = { ...garage, picture: value };
  return json(200, state.garage);
};

describe("a place's picture", () => {
  test("is added by sending the file itself, then shown", async () => {
    const { user } = open(place, {}, (state) => ({ [placePut]: () => stored(state, picture(1)) }));
    expect(await screen.findByText("Take a photo or choose a file.")).toBeVisible();
    expect(screen.queryByRole("button", { name: "Take a photo" })).toBeNull();
    await user.upload(fileInput(), jpeg());
    await waitFor(() => expect(image("Garage")).not.toBeNull());
    expect(image("Garage")).toHaveAttribute("src", `/api/v1/pictures/${picture(1).id}?size=large`);
    expect(server.bodies[placePut]).toEqual(["jpeg bytes"]);
    await waitFor(() => expect(key("Replace the picture")).toHaveFocus());
  });

  test("on a touch screen the camera and the files have a key each", async () => {
    vi.stubGlobal("matchMedia", (query: string) => ({
      matches: query === "(pointer: coarse)",
      addEventListener: () => undefined,
      removeEventListener: () => undefined,
    }));
    const { user } = open(place);
    await screen.findByRole("button", { name: "Take a photo" });
    expect(fileInput("camera")).toHaveAttribute("capture", "environment");
    expect(fileInput("file")).not.toHaveAttribute("capture");
    const opened: string[] = [];
    for (const input of [fileInput("camera"), fileInput("file")])
      input.addEventListener("click", () => opened.push(input.dataset.picture!));
    await user.click(key("Take a photo"));
    await user.click(key("Choose a file"));
    expect(opened).toEqual(["camera", "file"]);
  });

  test("two choices while the first is on its way are one request", async () => {
    let release: () => void = () => undefined;
    const wait = new Promise<void>((resolve) => (release = resolve));
    open(place, {}, (state) => ({
      [placePut]: async () => (await wait, stored(state, picture(1))),
    }));
    await screen.findByRole("button", { name: "Add a picture" });
    act(() => {
      for (let press = 0; press < 2; press += 1) fireEvent.change(fileInput(), { target: { files: [jpeg()] } });
    });
    expect(screen.getByText("Sending the picture…")).toBeVisible();
    await waitFor(() => expect(count(placePut)).toBeGreaterThan(0));
    expect(count(placePut)).toBe(1);
    act(() => release());
    await waitFor(() => expect(image("Garage")).not.toBeNull());
  });

  test("is replaced", async () => {
    const { user } = open(place, { garage: { ...garage, picture: picture(1) } }, (state) => ({
      [placePut]: () => stored(state, picture(2)),
    }));
    await screen.findByRole("img", { name: "Picture of Garage" });
    await user.upload(fileInput(), jpeg());
    await waitFor(() => expect(image("Garage")).toHaveAttribute("src", `/api/v1/pictures/${picture(2).id}?size=large`));
  });

  test("is removed only after a confirmation, once", async () => {
    const { user } = open(place, { garage: { ...garage, picture: picture(1) } }, (state) => ({
      [placeDelete]: () => {
        state.garage = garage;
        return noContent();
      },
    }));
    await screen.findByRole("img", { name: "Picture of Garage" });
    await user.click(key("Remove the picture"));
    const dialog = screen.getByRole("dialog", { name: "Remove this picture?" });
    expect(dialog).toHaveTextContent("The picture of Garage is erased.");
    await user.click(within(dialog).getByRole("button", { name: "Keep it" }));
    expect(count(placeDelete)).toBe(0);
    await user.click(key("Remove the picture"));
    const confirm = within(screen.getByRole("dialog")).getByRole("button", { name: "Remove picture" });
    act(() => {
      confirm.click();
      confirm.click();
    });
    await waitFor(() => expect(image("Garage")).toBeNull());
    expect(count(placeDelete)).toBe(1);
    await waitFor(() => expect(key("Add a picture")).toHaveFocus());
  });

  test("a failed removal is said in the dialog", async () => {
    const { user } = open(place, { garage: { ...garage, picture: picture(1) } }, () => ({
      [placeDelete]: () => error(500, "internal"),
    }));
    await screen.findByRole("img", { name: "Picture of Garage" });
    await user.click(key("Remove the picture"));
    await user.click(within(screen.getByRole("dialog")).getByRole("button", { name: "Remove picture" }));
    expect(await screen.findByText(/could not be removed/)).toBeVisible();
    expect(image("Garage")).not.toBeNull();
  });

  test.each([
    [400, "upload_interrupted"],
    [409, "too_many_pictures"],
    [413, "payload_too_large"],
    [415, "unsupported_media_type"],
    [422, "unsupported_picture"],
    [422, "unreadable_picture"],
    [422, "picture_too_many_pixels"],
    [429, "too_many_requests"],
    [503, "unavailable"],
  ])("a %i %s refusal is said in the server's words", async (status, code) => {
    const { user } = open(place, {}, () => ({ [placePut]: () => error(status, code) }));
    await screen.findByRole("button", { name: "Add a picture" });
    await user.upload(fileInput(), jpeg());
    expect(await screen.findByText("Server words.")).toBeVisible();
    expect(image("Garage")).toBeNull();
  });

  test.each([
    ["a network error", () => Promise.reject(new TypeError("Failed to fetch"))],
    ["a request the server cannot name", () => Promise.resolve(error(400, "invalid_request"))],
  ])("%s gets a general line", async (_, answer) => {
    const { user } = open(place, {}, () => ({ [placePut]: answer }));
    await screen.findByRole("button", { name: "Add a picture" });
    await user.upload(fileInput(), jpeg());
    expect(await screen.findByText("The picture was not saved. Try again in a moment.")).toBeVisible();
  });

  const proxyAnswers = [
    ["a page of its own", () => new Response("<html>413 Request Entity Too Large</html>", { status: 413 })],
    ["an empty body", () => new Response(null, { status: 413, headers: { "Content-Length": "0" } })],
    ["JSON without a code", () => json(413, { message: "Proxy words." })],
  ] as const;

  test.each(proxyAnswers)(
    "a 413 from in front of the server, with %s, does not ask to try again",
    async (_, answer) => {
      const { user } = open(place, {}, () => ({ [placePut]: answer }));
      await screen.findByRole("button", { name: "Add a picture" });
      await user.upload(fileInput(), jpeg());
      expect(await screen.findByText("The server did not accept a picture this large.")).toBeVisible();
      expect(screen.queryByText(/Try again|Proxy words/)).toBeNull();
    },
  );

  test.each(proxyAnswers)("after the member left, a 413 with %s is said once, without a retry", async (_, answer) => {
    let release: () => void = () => undefined;
    const wait = new Promise<void>((resolve) => (release = resolve));
    const { user } = open(place, {}, () => ({ [placePut]: async () => (await wait, answer()) }));
    await screen.findByRole("button", { name: "Add a picture" });
    await user.upload(fileInput(), jpeg());
    await user.click(screen.getAllByRole("link", { name: "Things" })[0]!);
    await screen.findByRole("heading", { level: 1, name: "Things" });
    act(() => release());
    const note = (await screen.findByText("The picture of Garage was not saved.")).parentElement!;
    expect(note).toHaveTextContent("The server did not accept a picture this large.");
    expect(note).not.toHaveTextContent(/Try again|Proxy words/);
  });

  test("a file of another kind or over 10 MB is refused before anything is sent", async () => {
    open(place);
    await screen.findByRole("button", { name: "Add a picture" });
    const choose = (file: File) => fireEvent.change(fileInput(), { target: { files: [file] } });
    choose(new File(["x"], "a.gif", { type: "image/gif" }));
    expect(screen.getByText("A picture has to be a JPEG, PNG or WebP file.")).toBeVisible();
    const big = jpeg();
    Object.defineProperty(big, "size", { value: 10_000_001 });
    choose(big);
    expect(screen.getByText(/larger than 10 MB/)).toBeVisible();
    expect(count(placePut)).toBe(0);
  });

  test("a picture that does not load keeps its keys, with a line in its place", async () => {
    open(place, { garage: { ...garage, picture: picture(1) } });
    fireEvent.error(await screen.findByRole("img", { name: "Picture of Garage" }));
    expect(image("Garage")).toBeNull();
    expect(screen.getByText("The picture did not load.")).toBeVisible();
    expect(key("Replace the picture")).toBeVisible();
    expect(key("Remove the picture")).toBeVisible();
    expect(screen.queryByRole("button", { name: "Add a picture" })).toBeNull();
  });

  test("on a touch screen with a picture, both keys say they replace it", async () => {
    vi.stubGlobal("matchMedia", (query: string) => ({
      matches: query === "(pointer: coarse)",
      addEventListener: () => undefined,
      removeEventListener: () => undefined,
    }));
    open(place, { garage: { ...garage, picture: picture(1) } });
    await screen.findByRole("button", { name: "Take a photo to replace the picture" });
    expect(key("Choose a file to replace the picture")).toHaveTextContent("Choose a file");
  });

  test.each([
    ["a network error", () => Promise.reject(new TypeError("Failed to fetch"))],
    ["a busy server", () => Promise.resolve(error(503, "unavailable"))],
  ])("after the member left, %s says once that the picture was not saved", async (_, answer) => {
    let release: () => void = () => undefined;
    const wait = new Promise<void>((resolve) => (release = resolve));
    const { user } = open(place, {}, () => ({ [placePut]: async () => (await wait, answer()) }));
    await screen.findByRole("button", { name: "Add a picture" });
    await user.upload(fileInput(), jpeg());
    await user.click(screen.getAllByRole("link", { name: "Things" })[0]!);
    await screen.findByRole("heading", { level: 1, name: "Things" });
    act(() => release());
    const note = (await screen.findByText("The picture of Garage was not saved.")).parentElement!;
    expect(note).toHaveTextContent("Try again in a moment.");
    expect(note.textContent!.match(/not saved|couldn’t be saved|Server words/g)).toHaveLength(1);
  });

  test("a failed replacement keeps the old picture", async () => {
    const { user } = open(place, { garage: { ...garage, picture: picture(1) } }, () => ({
      [placePut]: () => error(422, "unreadable_picture"),
    }));
    await screen.findByRole("img", { name: "Picture of Garage" });
    await user.upload(fileInput(), jpeg());
    expect(await screen.findByText("Server words.")).toBeVisible();
    expect(image("Garage")).toHaveAttribute("src", `/api/v1/pictures/${picture(1).id}?size=large`);
  });

  test.each([
    [429, "too_many_requests"],
    [503, "unavailable"],
  ])("a removal refused with %i says the server's words", async (status, code) => {
    const { user } = open(place, { garage: { ...garage, picture: picture(1) } }, () => ({
      [placeDelete]: () => error(status, code),
    }));
    await screen.findByRole("img", { name: "Picture of Garage" });
    await user.click(key("Remove the picture"));
    await user.click(within(screen.getByRole("dialog")).getByRole("button", { name: "Remove picture" }));
    expect(await within(screen.getByRole("dialog")).findByText("Server words.")).toBeVisible();
  });

  test("a failure after the member left is still said", async () => {
    const answer = held(() => error(422, "unreadable_picture"));
    const { user } = open(place, {}, () => ({ [placePut]: answer.handler }));
    await screen.findByRole("button", { name: "Add a picture" });
    await user.upload(fileInput(), jpeg());
    await user.click(screen.getAllByRole("link", { name: "Things" })[0]!);
    await screen.findByRole("heading", { level: 1, name: "Things" });
    act(() => answer.release());
    expect(await screen.findByText("The picture of Garage was not saved.")).toBeVisible();
    expect(screen.getByText("Server words.")).toBeVisible();
    await user.click(key("Dismiss"));
    expect(screen.queryByText("The picture of Garage was not saved.")).toBeNull();
    expect(screen.getByRole("main")).toHaveFocus();
  });

  test("changed in another window, it follows", async () => {
    const { state } = open(place, { garage: { ...garage, picture: picture(1) } });
    await screen.findByRole("img", { name: "Picture of Garage" });
    state.garage = { ...garage, picture: picture(3) };
    const socket = FakeWebSocket.all[0]!;
    act(() => socket.open());
    act(() => socket.receive({ type: "places.changed" }));
    await waitFor(() => expect(image("Garage")).toHaveAttribute("src", `/api/v1/pictures/${picture(3).id}?size=large`));
  });

  test("Home's picture is on the Things screen", async () => {
    server = mockSession(sam, {
      "GET /api/v1/places": () => json(200, [{ ...testHome, picture: picture(4) }]),
    });
    renderApp("/things");
    expect(await screen.findByRole("img", { name: "Picture of Home" })).toBeVisible();
    expect(screen.getByRole("heading", { name: "Picture of Home" })).toBeVisible();
  });
});

describe("item rows", () => {
  test("show the small picture, loaded lazily, with no text of its own", async () => {
    open(place, { drill: { ...drill, picture: picture(5) } });
    const link = await screen.findByRole("link", { name: "Drill" });
    const img = link.closest("li")!.querySelector("img")!;
    expect(img).toHaveAttribute("src", `/api/v1/pictures/${picture(5).id}?size=small`);
    expect(img).toHaveAttribute("loading", "lazy");
    expect(img).toHaveAttribute("alt", "");
    fireEvent.error(img);
    expect(link.closest("li")!.querySelector("img")).toBeNull();
  });
});

describe("the item form", () => {
  test("adding and removing a picture keeps what was typed", async () => {
    const { user } = open(`/things/items/${drill.id}`, {}, (state) => ({
      [itemPut]: () => {
        state.drill = { ...drill, picture: picture(1) };
        return json(200, state.drill);
      },
      [`DELETE /api/v1/items/${drill.id}/picture`]: () => {
        state.drill = drill;
        return noContent();
      },
    }));
    const name = await screen.findByRole("textbox", { name: "Name" });
    await user.clear(name);
    await user.type(name, "Big drill");
    await user.upload(fileInput(), jpeg());
    await screen.findByRole("img", { name: "Picture of Drill" });
    await user.click(key("Remove the picture"));
    await user.click(within(screen.getByRole("dialog")).getByRole("button", { name: "Remove picture" }));
    await waitFor(() => expect(image("Drill")).toBeNull());
    expect(name).toHaveValue("Big drill");
  });

  const saw: Item = { id: id(7), place_id: garage.id, name: "Saw" };
  const sawPut = `PUT /api/v1/items/${saw.id}/picture`;
  const { createObjectURL, revokeObjectURL } = URL;
  const revoke = vi.fn();
  afterEach(() => {
    URL.createObjectURL = createObjectURL;
    URL.revokeObjectURL = revokeObjectURL;
    revoke.mockClear();
  });
  async function newSaw(
    answer: () => Response | Promise<Response>,
    add = () => json(201, saw) as Response | Promise<Response>,
  ) {
    URL.createObjectURL = () => "blob:chosen";
    URL.revokeObjectURL = revoke;
    const opened = open(`/things/items/new?place=${garage.id}`, {}, () => ({
      "POST /api/v1/items": () => add(),
      [`GET /api/v1/items/${saw.id}`]: () => json(200, saw),
      [sawPut]: answer,
    }));
    await opened.user.type(await screen.findByRole("textbox", { name: "Name" }), "Saw");
    await opened.user.upload(fileInput(), jpeg());
    expect(image("Saw")).toHaveAttribute("src", "blob:chosen");
    expect(count(sawPut)).toBe(0);
    return opened;
  }

  test("a new item's picture is sent once, after the item is saved", async () => {
    const { user } = await newSaw(() => json(200, { ...saw, picture: picture(1) }));
    await user.dblClick(key("Save"));
    await waitFor(() => expect(count(sawPut)).toBe(1));
    expect(count("POST /api/v1/items")).toBe(1);
  });

  test("when a new item's picture is refused, the saved item says why", async () => {
    const { user } = await newSaw(() => error(422, "unreadable_picture"));
    await user.click(key("Save"));
    expect(await screen.findByRole("heading", { name: "Edit item" })).toBeVisible();
    expect(screen.getByText("Server words.")).toBeVisible();
    expect(count("POST /api/v1/items")).toBe(1);
  });

  test("a chosen picture can be taken back before saving, without a dialog", async () => {
    const { user } = await newSaw(() => noContent());
    key("Remove the picture").focus();
    await user.keyboard("{Enter}");
    await waitFor(() => expect(image("Saw")).toBeNull());
    expect(screen.queryByRole("dialog")).toBeNull();
    await waitFor(() => expect(key("Add a picture")).toHaveFocus());
    expect(await screen.findByText("Picture removed.")).toBeInTheDocument();
    expect(revoke).toHaveBeenCalledWith("blob:chosen");
  });

  test("the held picture cannot be changed while the item is being saved", async () => {
    const added = held(() => json(201, saw));
    const { user } = await newSaw(() => json(200, { ...saw, picture: picture(1) }), added.handler);
    await user.click(key("Save"));
    expect(key("Remove the picture")).toHaveAttribute("aria-disabled", "true");
    await user.click(key("Remove the picture"));
    fireEvent.change(fileInput(), { target: { files: [new File(["other"], "o.png", { type: "image/png" })] } });
    expect(image("Saw")).not.toBeNull();
    act(() => added.release());
    await waitFor(() => expect(server.bodies[sawPut]).toEqual(["jpeg bytes"]));
  });

  test("sending a new item's picture is said while it happens", async () => {
    const sent = held(() => json(200, { ...saw, picture: picture(1) }));
    const scrolled = vi.fn();
    Element.prototype.scrollIntoView = scrolled;
    const { user } = await newSaw(sent.handler);
    await user.click(key("Save"));
    const line = await screen.findByText("Sending the picture…");
    expect(line.closest('[role="status"]')).not.toBeNull();
    // The keys are pinned on a phone and the line may be below them: it is brought into view.
    await waitFor(() => expect(scrolled.mock.contexts).toContain(line));
    delete (Element.prototype as Partial<Element>).scrollIntoView;
    act(() => sent.release());
  });

  test("leaving while a new item's picture is sent, a failure is still said", async () => {
    const sent = held(() => error(422, "unreadable_picture"));
    const { user } = await newSaw(sent.handler);
    await user.click(key("Save"));
    await screen.findByText("Sending the picture…");
    await user.click(screen.getByRole("link", { name: "Cancel" }));
    const scrolled = vi.fn();
    Element.prototype.scrollIntoView = scrolled;
    act(() => sent.release());
    const note = await screen.findByText("The picture of Saw was not saved.");
    // The next screen may be scrolled down: the note is brought into view.
    await waitFor(() => expect(scrolled.mock.contexts).toContain(note.parentElement));
    delete (Element.prototype as Partial<Element>).scrollIntoView;
  });

  test("a network error on a new item's picture is said on the saved item, in view and focused", async () => {
    const scrolled = vi.fn();
    Element.prototype.scrollIntoView = scrolled;
    const { user } = await newSaw(() => Promise.reject(new TypeError("Failed to fetch")));
    await user.click(key("Save"));
    const note = await screen.findByText("The picture was not saved. Try again in a moment.");
    await waitFor(() => expect(note).toHaveFocus());
    expect(scrolled.mock.contexts).toContain(note);
    delete (Element.prototype as Partial<Element>).scrollIntoView;
    expect(count("POST /api/v1/items")).toBe(1);
  });
});

describe("the carried note", () => {
  test("is said once: it does not come back with the history entry", async () => {
    server = mockSession(sam, {
      "GET /api/v1/places": () => json(200, [testHome, garage]),
      [`GET /api/v1/items/${drill.id}`]: () => json(200, drill),
    });
    const view = renderApp({ pathname: `/things/items/${drill.id}`, state: { pictureNote: "Old words." } });
    expect(await screen.findByText("Old words.")).toBeVisible();
    await waitFor(() => expect(view.historyState()).toBeNull());
  });
});

describe("a removal whose lists are read twice", () => {
  test("says so and moves the keyboard once the picture has left", async () => {
    let removed = false;
    let reads = 0;
    const second = held(() => json(200, drill));
    const { user } = open(`/things/items/${drill.id}`, { drill: { ...drill, picture: picture(1) } }, (state) => ({
      [`GET /api/v1/items/${drill.id}`]: () => {
        if (!removed) return json(200, state.drill);
        reads += 1;
        // The first read never lands: the live message cancels it.
        return reads === 1 ? new Promise<Response>(() => undefined) : second.handler();
      },
      [`DELETE /api/v1/items/${drill.id}/picture`]: () => {
        removed = true;
        return noContent();
      },
    }));
    await screen.findByRole("img", { name: "Picture of Drill" });
    await user.click(key("Remove the picture"));
    await user.click(within(screen.getByRole("dialog")).getByRole("button", { name: "Remove picture" }));
    await waitFor(() => expect(reads).toBe(1));
    const socket = FakeWebSocket.all[0]!;
    act(() => socket.open());
    act(() => socket.receive({ type: "items.changed" }));
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
    expect(screen.queryByText("Picture removed.")).toBeNull();
    act(() => second.release());
    await waitFor(() => expect(key("Add a picture")).toHaveFocus());
    expect(await screen.findByText("Picture removed.")).toBeInTheDocument();
  });
});

describe("small pictures away from the place", () => {
  const path = [
    { id: testHome.id, name: "Home" },
    { id: garage.id, name: "Garage" },
  ];
  const row = (name: string) => screen.getByRole("link", { name }).closest("li")!;
  const source = (name: string) => row(name).querySelector("img")?.getAttribute("src") ?? null;
  const small = (n: number) => `/api/v1/pictures/${picture(n).id}?size=small`;
  const changed = () => {
    const socket = FakeWebSocket.all[0]!;
    act(() => socket.open());
    act(() => socket.receive({ type: "items.changed" }));
  };

  test.each([
    ["Running low", "/things/lists?tab=low", "low-items"],
    ["Expiring soon", "/things/lists", "expiring-items"],
  ])("%s shows them and follows a change", async (_, at, list) => {
    let held = picture(5);
    server = mockSession(sam, {
      "GET /api/v1/places": () => json(200, [testHome, garage]),
      [`GET /api/v1/${list}`]: () =>
        json(200, { today: "2027-03-01", more: false, items: [{ ...drill, path, picture: held }] }),
    });
    renderApp(at);
    await screen.findByRole("link", { name: "Drill" });
    expect(source("Drill")).toBe(small(5));
    expect(row("Drill").querySelector("img")).toHaveAttribute("alt", "");
    held = picture(6);
    changed();
    await waitFor(() => expect(source("Drill")).toBe(small(6)));
  });

  test("Find shows them on items, not on places, and follows a change", async () => {
    let held = picture(5);
    server = mockSession(sam, {
      "GET /api/v1/places": () => json(200, [testHome, garage]),
      [`GET /api/v1/places/${testHome.id}/items`]: () => json(200, { items: [] }),
      "GET /api/v1/search": () =>
        json(200, {
          more: false,
          results: [
            { kind: "item", id: drill.id, name: "Drill", path, picture: held },
            { kind: "place", id: garage.id, name: "Garage shelf", path, picture: picture(7) },
          ],
        }),
    });
    renderApp("/things?q=r");
    await screen.findByRole("link", { name: "Drill" });
    expect(source("Drill")).toBe(small(5));
    expect(row("Garage shelf").querySelector("img")).toBeNull();
    held = picture(6);
    changed();
    await waitFor(() => expect(source("Drill")).toBe(small(6)));
  });
});
