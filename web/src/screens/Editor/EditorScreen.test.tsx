import { act, fireEvent, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { json, mockSession, renderApp, sam } from "../../test/server";
import { FakeWebSocket } from "../../test/fakeWebSocket";
import { memberKeys } from "../../members/queries";
import { taskKeys } from "../../tasks/queries";
import { alex, emptyNow, garage, id, kitchen, samMember, task, type Now, type Task } from "../../test/tasks";

let server: ReturnType<typeof mockSession>;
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
const refusal = (status: number, code: string, message = "Server words.") => json(status, { code, message });
const preview = () => json(200, { sentence: "Once, on Saturday 12 December 2026.", note: "", nextDates: ["2026-12-12"] });

const today = "2026-12-02";
type Handlers = NonNullable<Parameters<typeof mockSession>[1]>;

async function open(path: string | { pathname: string; state: unknown }, extra: Handlers = {}, now: Now = emptyNow(today)) {
  server = mockSession(sam, {
    "GET /api/v1/now": () => json(200, now),
    "GET /api/v1/members": () => json(200, [samMember, alex]),
    "GET /api/v1/rooms": () => json(200, [kitchen, garage]),
    "POST /api/v1/schedule/preview": preview,
    ...extra,
  });
  const view = renderApp(path);
  return { user: userEvent.setup(), ...view };
}
/** The new-task editor, drawn. */
async function openNew(extra: Handlers = {}, from?: string) {
  const view = await open(from ? { pathname: "/tasks/new", state: { from } } : "/tasks/new", extra);
  await screen.findByLabelText("Title");
  return view;
}
const saved = (n = 1): Task => task(n, "Saved", { schedule: { kind: "oneOff", when: { mode: "scheduledDay", date: today } } });

test("a new task starts empty, on a day, today, with nobody and no room; the panels are numbered and the repeating choices are absent", async () => {
  await openNew();
  expect(screen.getByRole("heading", { level: 1, name: "New task" })).toBeVisible();
  const title = screen.getByLabelText("Title");
  expect(title).toHaveValue("");
  expect(title).toHaveAttribute("placeholder", "What needs doing?");
  expect(screen.getByRole("radio", { name: "On a day" })).toBeChecked();
  expect(screen.getByLabelText("Scheduled day")).toHaveValue(today);
  expect(screen.getByRole("radio", { name: "Nobody" })).toBeChecked();
  expect(screen.getByRole("combobox", { name: "Room" })).toHaveValue("");
  expect(screen.getByRole("combobox", { name: "Room" })).toHaveDisplayValue("No room");
  expect(screen.getAllByRole("heading", { level: 2 }).map((h) => h.textContent)).toEqual(["What", "When", "Who and where"]);
  expect(screen.getByRole("button", { name: "Add task" })).toBeVisible();
  expect(screen.getByRole("link", { name: "Cancel" })).toBeVisible();
  expect(screen.getByRole("link", { name: /Back/ })).toBeVisible();
  for (const absent of [/one-off/i, /repeats/i, /if the day passes/i, /ends on a date/i, /done before/i, /pause/i, /delete/i]) {
    expect(screen.queryByText(absent)).toBeNull();
  }
});

test("Person offers Nobody and each member, Room offers No room and the rooms in order", async () => {
  await openNew();
  const person = screen.getByRole("group", { name: "Person" });
  expect(within(person).getAllByRole("radio").map((radio) => (radio.closest("label") as HTMLElement).textContent)).toEqual(["Nobody", "Sam", "Alex"]);
  expect(within(screen.getByRole("combobox", { name: "Room" })).getAllByRole("option").map((option) => option.textContent)).toEqual(["No room", "Kitchen", "Garage"]);
});

test("In plain words shows the server's sentence and the Person and Room facts", async () => {
  const { user } = await openNew();
  expect(await screen.findByText("Once, on Saturday 12 December 2026.")).toBeVisible();
  await user.click(screen.getByRole("radio", { name: "Alex" }));
  await user.selectOptions(screen.getByRole("combobox", { name: "Room" }), "Garage");
  const side = screen.getByText("In plain words").closest("aside") as HTMLElement;
  expect(within(side).getByText("Alex")).toBeVisible();
  expect(within(side).getByText("Garage")).toBeVisible();
});

test("the date field is hidden for No date and is labelled by what it is", async () => {
  const { user } = await openNew();
  await user.click(screen.getByRole("radio", { name: "By a deadline" }));
  expect(screen.getByLabelText("Deadline")).toBeVisible();
  await user.click(screen.getByRole("radio", { name: "No date" }));
  expect(screen.queryByLabelText("Deadline")).toBeNull();
  expect(screen.queryByLabelText("Scheduled day")).toBeNull();
});

test("saving a new task posts every field and returns to Now", async () => {
  const { user } = await openNew({ "POST /api/v1/tasks": () => json(201, saved()) });
  await user.type(screen.getByLabelText("Title"), "Take the recycling out");
  await user.type(screen.getByLabelText("Notes (optional)"), "Blue bin{Enter}Before 7");
  await user.click(screen.getByRole("radio", { name: "Sam" }));
  await user.selectOptions(screen.getByRole("combobox", { name: "Room" }), "Kitchen");
  await user.click(screen.getByRole("button", { name: "Add task" }));
  await screen.findByRole("heading", { level: 1, name: "Now" });
  expect(server.bodies["POST /api/v1/tasks"]).toEqual([
    {
      title: "Take the recycling out",
      notes: "Blue bin\nBefore 7",
      schedule: { kind: "oneOff", when: { mode: "scheduledDay", date: today } },
      assignee_id: samMember.id,
      room_id: kitchen.id,
    },
  ]);
});

test("a task with nothing optional leaves the optional fields out", async () => {
  const { user } = await openNew({ "POST /api/v1/tasks": () => json(201, saved()) });
  await user.type(screen.getByLabelText("Title"), "Sweep");
  await user.click(screen.getByRole("radio", { name: "No date" }));
  await user.click(screen.getByRole("button", { name: "Add task" }));
  await screen.findByRole("heading", { level: 1, name: "Now" });
  expect(server.bodies["POST /api/v1/tasks"]).toEqual([{ title: "Sweep", schedule: { kind: "oneOff", when: { mode: "noDate" } } }]);
});

test("a title is not cut while typing, however long", async () => {
  const { user } = await openNew();
  const long = "x".repeat(150);
  await user.click(screen.getByLabelText("Title"));
  await user.paste(long);
  expect(screen.getByLabelText("Title")).toHaveValue(long);
});

test("an empty title gets its note on submit, with no request", async () => {
  const { user } = await openNew();
  await user.type(screen.getByLabelText("Title"), "   ");
  await user.click(screen.getByRole("button", { name: "Add task" }));
  expect(await screen.findByText("A task needs a title with at least one visible character.")).toBeVisible();
  expect(screen.getByLabelText("Title")).toHaveFocus();
  expect(screen.getByLabelText("Title")).toBeInvalid();
  expect(count("POST /api/v1/tasks")).toBe(0);
});

test("a day that was cleared gets its note on submit, with no request", async () => {
  const { user } = await openNew();
  await user.type(screen.getByLabelText("Title"), "Sweep");
  fireEvent.change(screen.getByLabelText("Scheduled day"), { target: { value: "" } });
  await user.click(screen.getByRole("button", { name: "Add task" }));
  expect(await screen.findByText("Pick a day for it, or choose No date.")).toBeVisible();
  expect(count("POST /api/v1/tasks")).toBe(0);
});

test.each([
  ["invalid_title", "Title", "Server words about the title."],
  ["invalid_notes", "Notes (optional)", "Server words about the notes."],
  ["invalid_schedule", "Scheduled day", "Server words about the day."],
])("%s is shown at the field concerned, in the server's words, and the typing stays", async (code, field, message) => {
  const { user } = await openNew({ "POST /api/v1/tasks": () => refusal(422, code, message) });
  await user.type(screen.getByLabelText("Title"), "Sweep");
  await user.click(screen.getByRole("button", { name: "Add task" }));
  expect(await screen.findByText(message)).toBeVisible();
  expect(screen.getByLabelText(field)).toHaveFocus();
  expect(screen.getByLabelText(field)).toHaveAccessibleDescription(message);
  expect(screen.getByLabelText("Title")).toHaveValue("Sweep");
});

test("member_not_found and room_not_found are shown at Person and at Room", async () => {
  const { user } = await openNew({ "POST /api/v1/tasks": () => refusal(422, "member_not_found", "That person is not in the household.") });
  await user.type(screen.getByLabelText("Title"), "Sweep");
  await user.click(screen.getByRole("radio", { name: "Sam" }));
  await user.click(screen.getByRole("button", { name: "Add task" }));
  expect(await screen.findByText("That person is not in the household.")).toBeVisible();
  expect(screen.getByRole("radio", { name: "Sam" })).toHaveFocus();
});

test("room_not_found is shown at the room", async () => {
  const { user } = await openNew({ "POST /api/v1/tasks": () => refusal(422, "room_not_found", "That room is gone.") });
  await user.type(screen.getByLabelText("Title"), "Sweep");
  await user.selectOptions(screen.getByRole("combobox", { name: "Room" }), "Kitchen");
  await user.click(screen.getByRole("button", { name: "Add task" }));
  expect(await screen.findByText("That room is gone.")).toBeVisible();
  expect(screen.getByRole("combobox", { name: "Room" })).toHaveFocus();
});

test.each([
  [409, "too_many_tasks", "The house is full of tasks."],
  [429, "too_many_requests", "Slow down for a moment."],
])("a refusal of %s is a plain note by the save key", async (status, code, message) => {
  const { user } = await openNew({ "POST /api/v1/tasks": () => refusal(status, code, message) });
  await user.type(screen.getByLabelText("Title"), "Sweep");
  await user.click(screen.getByRole("button", { name: "Add task" }));
  const note = await screen.findByText(message);
  expect(note).toBeVisible();
  expect(note.closest("aside")).not.toBeNull();
  // and it can be tried again
  expect(screen.getByRole("button", { name: "Add task" })).not.toHaveAttribute("aria-disabled");
});

test("a server that is busy says so in its own words by the save key", async () => {
  const { user } = await openNew({ "POST /api/v1/tasks": () => refusal(503, "unavailable", "Busy.") });
  await user.type(screen.getByLabelText("Title"), "Sweep");
  await user.click(screen.getByRole("button", { name: "Add task" }));
  expect((await screen.findByText("Busy.")).closest("aside")).not.toBeNull();
  expect(screen.getByLabelText("Title")).toHaveValue("Sweep");
});

test("anything unexpected gets our plain note by the save key", async () => {
  const { user } = await openNew({ "POST /api/v1/tasks": () => refusal(500, "internal", "Boom.") });
  await user.type(screen.getByLabelText("Title"), "Sweep");
  await user.click(screen.getByRole("button", { name: "Add task" }));
  expect(await screen.findByText("That did not work. Try again in a moment.")).toBeVisible();
});

test("Enter twice sends one request", async () => {
  const answer = held(() => json(201, saved()));
  const { user } = await openNew({ "POST /api/v1/tasks": answer.handler });
  await user.type(screen.getByLabelText("Title"), "Sweep");
  const title = screen.getByLabelText("Title");
  act(() => {
    fireEvent.submit(title.closest("form") as HTMLFormElement);
    fireEvent.submit(title.closest("form") as HTMLFormElement);
  });
  answer.release();
  await screen.findByRole("heading", { level: 1, name: "Now" });
  expect(count("POST /api/v1/tasks")).toBe(1);
});

test("Enter then a click sends one request", async () => {
  const answer = held(() => json(201, saved()));
  const { user } = await openNew({ "POST /api/v1/tasks": answer.handler });
  await user.type(screen.getByLabelText("Title"), "Sweep");
  act(() => {
    fireEvent.submit(screen.getByLabelText("Title").closest("form") as HTMLFormElement);
    screen.getByRole("button", { name: "Add task" }).click();
  });
  answer.release();
  await screen.findByRole("heading", { level: 1, name: "Now" });
  expect(count("POST /api/v1/tasks")).toBe(1);
});

test("two clicks on the save key send one request", async () => {
  const answer = held(() => json(201, saved()));
  const { user } = await openNew({ "POST /api/v1/tasks": answer.handler });
  await user.type(screen.getByLabelText("Title"), "Sweep");
  pressTwice(screen.getByRole("button", { name: "Add task" }));
  answer.release();
  await screen.findByRole("heading", { level: 1, name: "Now" });
  expect(count("POST /api/v1/tasks")).toBe(1);
});

test("a refused save can be pressed again afterwards", async () => {
  let refuse = true;
  const { user } = await openNew({ "POST /api/v1/tasks": () => (refuse ? refusal(429, "too_many_requests", "Slow down.") : json(201, saved())) });
  await user.type(screen.getByLabelText("Title"), "Sweep");
  await user.click(screen.getByRole("button", { name: "Add task" }));
  await screen.findByText("Slow down.");
  refuse = false;
  await user.click(screen.getByRole("button", { name: "Add task" }));
  await screen.findByRole("heading", { level: 1, name: "Now" });
  expect(count("POST /api/v1/tasks")).toBe(2);
});

test("it returns to the screen it was opened from, and to Now when that is unknown", async () => {
  const { user } = await openNew({ "POST /api/v1/tasks": () => json(201, saved()) }, "/house");
  await user.type(screen.getByLabelText("Title"), "Sweep");
  await user.click(screen.getByRole("button", { name: "Add task" }));
  await screen.findByRole("heading", { level: 1, name: "House" });
});

test("Cancel and Back return to where it was opened from", async () => {
  await openNew({}, "/house");
  expect(screen.getByRole("link", { name: "Cancel" })).toHaveAttribute("href", "/house");
  expect(screen.getByRole("link", { name: /Back/ })).toHaveAttribute("href", "/house");
});

test("a task saved on a later day says so on Now, once", async () => {
  const later: Task = task(1, "Saved", { schedule: { kind: "oneOff", when: { mode: "scheduledDay", date: "2026-12-12" } } });
  const { user } = await openNew({ "POST /api/v1/tasks": () => json(201, later) });
  fireEvent.change(screen.getByLabelText("Scheduled day"), { target: { value: "2026-12-12" } });
  await user.type(screen.getByLabelText("Title"), "Sweep");
  await user.click(screen.getByRole("button", { name: "Add task" }));
  expect(await screen.findByText("Saved. It will show on Now on Saturday 12 December 2026.")).toBeVisible();
});

test("a task saved for a later day goes to Now, which says so, even when the editor was opened from House", async () => {
  const later: Task = task(1, "Saved", { schedule: { kind: "oneOff", when: { mode: "scheduledDay", date: "2026-12-12" } } });
  const { user } = await openNew({ "POST /api/v1/tasks": () => json(201, later) }, "/house");
  fireEvent.change(screen.getByLabelText("Scheduled day"), { target: { value: "2026-12-12" } });
  await user.type(screen.getByLabelText("Title"), "Sweep");
  await user.click(screen.getByRole("button", { name: "Add task" }));
  await screen.findByRole("heading", { level: 1, name: "Now" });
  expect(await screen.findByText("Saved. It will show on Now on Saturday 12 December 2026.")).toBeVisible();
});

test("while a save is on its way the form is busy: what is typed then changes nothing, and the request carries what was on screen", async () => {
  const answer = held(() => json(201, saved()));
  const { user } = await openNew({ "POST /api/v1/tasks": answer.handler });
  await user.type(screen.getByLabelText("Title"), "Sweep");
  await user.click(screen.getByRole("button", { name: "Add task" }));
  await waitFor(() => expect(count("POST /api/v1/tasks")).toBe(1));
  for (const field of [screen.getByLabelText("Title"), screen.getByLabelText("Notes (optional)"), screen.getByLabelText("Scheduled day"), screen.getByRole("combobox", { name: "Room" })]) {
    expect(field).toHaveAttribute("aria-disabled", "true");
  }
  expect(screen.getByRole("radio", { name: "Alex" })).toHaveAttribute("aria-disabled", "true");
  await user.type(screen.getByLabelText("Title"), " the porch");
  await user.click(screen.getByRole("radio", { name: "Alex" }));
  await user.selectOptions(screen.getByRole("combobox", { name: "Room" }), "Kitchen");
  expect(screen.getByLabelText("Title")).toHaveValue("Sweep");
  expect(screen.getByRole("radio", { name: "Nobody" })).toBeChecked();
  expect(screen.getByRole("combobox", { name: "Room" })).toHaveValue("");
  answer.release();
  await screen.findByRole("heading", { level: 1, name: "Now" });
  expect(server.bodies["POST /api/v1/tasks"]).toEqual([{ title: "Sweep", schedule: { kind: "oneOff", when: { mode: "scheduledDay", date: today } } }]);
});

test("a save answered after the member has left the editor takes nobody anywhere", async () => {
  const answer = held(() => json(201, saved()));
  const { user } = await openNew({ "POST /api/v1/tasks": answer.handler }, "/now");
  await user.type(screen.getByLabelText("Title"), "Sweep");
  await user.click(screen.getByRole("button", { name: "Add task" }));
  await waitFor(() => expect(count("POST /api/v1/tasks")).toBe(1));
  await user.click(screen.getAllByRole("link", { name: /House/ })[0]!);
  await screen.findByRole("heading", { level: 1, name: "House" });
  answer.release();
  await new Promise((resolve) => setTimeout(resolve, 100)); // the answer has landed
  expect(screen.getByRole("heading", { level: 1, name: "House" })).toBeVisible();
});

test("a task saved for today or with a deadline says nothing of the kind", async () => {
  const deadline: Task = task(1, "Saved", { schedule: { kind: "oneOff", when: { mode: "deadline", date: "2026-12-12" } } });
  const { user } = await openNew({ "POST /api/v1/tasks": () => json(201, deadline) });
  await user.click(screen.getByRole("radio", { name: "By a deadline" }));
  await user.type(screen.getByLabelText("Title"), "Sweep");
  await user.click(screen.getByRole("button", { name: "Add task" }));
  await screen.findByRole("heading", { level: 1, name: "Now" });
  expect(screen.queryByText(/Saved\. It will show/)).toBeNull();
});

describe("editing", () => {
  const existing = task(7, "Bulk trash to the curb", {
    notes: "Old paint cans go to the depot.",
    schedule: { kind: "oneOff", when: { mode: "deadline", date: "2026-12-20" } },
    assignee_id: alex.id,
    room_id: garage.id,
  });
  const path = `/api/v1/tasks/${existing.id}`;
  async function openExisting(extra: Handlers = {}) {
    const view = await open(`/tasks/${existing.id}`, { [`GET ${path}`]: () => json(200, existing), ...extra });
    await screen.findByLabelText("Title");
    return view;
  }

  test("it loads the task into the form, with its title as the heading", async () => {
    await openExisting();
    expect(screen.getByRole("heading", { level: 1, name: "Bulk trash to the curb" })).toBeVisible();
    expect(screen.getByText("Edit task")).toBeVisible(); // the eyebrow
    expect(screen.getByLabelText("Title")).toHaveValue("Bulk trash to the curb");
    expect(screen.getByLabelText("Notes (optional)")).toHaveValue("Old paint cans go to the depot.");
    expect(screen.getByRole("radio", { name: "By a deadline" })).toBeChecked();
    expect(screen.getByLabelText("Deadline")).toHaveValue("2026-12-20");
    expect(screen.getByRole("radio", { name: "Alex" })).toBeChecked();
    expect(screen.getByRole("combobox", { name: "Room" })).toHaveDisplayValue("Garage");
    expect(screen.getByRole("button", { name: "Save task" })).toBeVisible();
  });

  test("saving sends a PUT with every field, so one emptied is sent as left out", async () => {
    const { user } = await openExisting({ [`PUT ${path}`]: () => json(200, existing) });
    await user.clear(screen.getByLabelText("Notes (optional)"));
    await user.click(screen.getByRole("radio", { name: "Nobody" }));
    await user.selectOptions(screen.getByRole("combobox", { name: "Room" }), "No room");
    await user.click(screen.getByRole("button", { name: "Save task" }));
    await screen.findByRole("heading", { level: 1, name: "Now" });
    expect(server.bodies[`PUT ${path}`]).toEqual([
      { title: "Bulk trash to the curb", schedule: { kind: "oneOff", when: { mode: "deadline", date: "2026-12-20" } } },
    ]);
  });

  test("a task with no date comes back as No date, and a day is offered when it is chosen", async () => {
    const undated = task(8, "Whenever");
    const url = `/api/v1/tasks/${undated.id}`;
    const { user } = await open(`/tasks/${undated.id}`, { [`GET ${url}`]: () => json(200, undated) });
    await screen.findByLabelText("Title");
    expect(screen.getByRole("radio", { name: "No date" })).toBeChecked();
    await user.click(screen.getByRole("radio", { name: "On a day" }));
    expect(screen.getByLabelText("Scheduled day")).toHaveValue(today);
  });

  test("a day before today is not refused by the browser: the server decides", async () => {
    const old = task(9, "From before", { schedule: { kind: "oneOff", when: { mode: "scheduledDay", date: "2026-11-20" } } });
    const url = `/api/v1/tasks/${old.id}`;
    const { user } = await open(`/tasks/${old.id}`, { [`GET ${url}`]: () => json(200, old), [`PUT ${url}`]: () => json(200, old) });
    await screen.findByLabelText("Title");
    await user.type(screen.getByLabelText("Title"), " renamed");
    await user.click(screen.getByRole("button", { name: "Save task" }));
    await screen.findByRole("heading", { level: 1, name: "Now" });
    expect(count(`PUT ${url}`)).toBe(1);
  });

  test("Enter twice on a task sends one PUT", async () => {
    const answer = held(() => json(200, existing));
    await openExisting({ [`PUT ${path}`]: answer.handler });
    const form = screen.getByLabelText("Title").closest("form") as HTMLFormElement;
    act(() => {
      fireEvent.submit(form);
      fireEvent.submit(form);
    });
    answer.release();
    await screen.findByRole("heading", { level: 1, name: "Now" });
    expect(count(`PUT ${path}`)).toBe(1);
  });

  test("what is typed is not replaced by a read of the task, nor by a live message", async () => {
    let remote = existing;
    const { user } = await openExisting({ [`GET ${path}`]: () => json(200, remote) });
    await user.type(screen.getByLabelText("Title"), " (mine)");
    const socket = FakeWebSocket.all[0]!;
    act(() => socket.open());
    // Somebody else renames it and gives it another room: the read brings something new.
    remote = { ...existing, title: "Bulk trash, renamed elsewhere", room_id: kitchen.id };
    act(() => socket.receive({ type: "tasks.changed" }));
    await screen.findByRole("heading", { level: 1, name: "Bulk trash, renamed elsewhere" });
    act(() => socket.receive({ type: "rooms.changed" }));
    await waitFor(() => expect(count("GET /api/v1/rooms")).toBeGreaterThan(1));
    expect(screen.getByLabelText("Title")).toHaveValue("Bulk trash to the curb (mine)");
    expect(screen.getByRole("combobox", { name: "Room" })).toHaveDisplayValue("Garage");
  });

  test("the page title follows the task's title once it is read", async () => {
    const answer = held(() => json(200, existing));
    await open(`/tasks/${existing.id}`, { [`GET ${path}`]: answer.handler });
    await screen.findByRole("heading", { level: 1, name: "Edit task" });
    answer.release();
    await screen.findByRole("heading", { level: 1, name: "Bulk trash to the curb" });
    await waitFor(() => expect(document.title).toBe("Bulk trash to the curb · Homeganizr"));
  });

  test("a room removed elsewhere while the editor is open falls back, visibly, to No room, and that is what is saved", async () => {
    let rooms = [garage];
    const { user } = await openExisting({ "GET /api/v1/rooms": () => json(200, rooms), [`PUT ${path}`]: () => json(200, existing) });
    expect(screen.getByRole("combobox", { name: "Room" })).toHaveDisplayValue("Garage");
    rooms = [];
    const socket = FakeWebSocket.all[0]!;
    act(() => socket.open());
    act(() => socket.receive({ type: "rooms.changed" }));
    await waitFor(() => expect(within(screen.getByRole("combobox", { name: "Room" })).getAllByRole("option")).toHaveLength(1));
    expect(screen.getByRole("combobox", { name: "Room" })).toHaveValue("");
    expect(screen.getByRole("combobox", { name: "Room" })).toHaveDisplayValue("No room");
    const side = screen.getByText("In plain words").closest("aside") as HTMLElement;
    expect(within(side).getByText("No room")).toBeVisible();
    await user.click(screen.getByRole("button", { name: "Save task" }));
    await screen.findByRole("heading", { level: 1, name: "Now" });
    expect(server.bodies[`PUT ${path}`]![0]).not.toHaveProperty("room_id");
    expect(server.bodies[`PUT ${path}`]![0]).toHaveProperty("assignee_id", alex.id);
  });

  test("a person who has left falls back, visibly, to Nobody, and that is what is saved", async () => {
    let members = [samMember, alex];
    const { user, client } = await openExisting({ "GET /api/v1/members": () => json(200, members), [`PUT ${path}`]: () => json(200, existing) });
    expect(screen.getByRole("radio", { name: "Alex" })).toBeChecked();
    members = [samMember];
    await act(() => client.refetchQueries({ queryKey: memberKeys.list })); // read again when the window comes back to the front
    await waitFor(() => expect(screen.queryByRole("radio", { name: "Alex" })).toBeNull());
    expect(screen.getByRole("radio", { name: "Nobody" })).toBeChecked();
    await user.click(screen.getByRole("button", { name: "Save task" }));
    await screen.findByRole("heading", { level: 1, name: "Now" });
    expect(server.bodies[`PUT ${path}`]![0]).not.toHaveProperty("assignee_id");
  });

  test("a task that is not there says so plainly, with a way back to Now", async () => {
    await open("/tasks/0198d000-0000-7000-8000-000000000099", {
      "GET /api/v1/tasks/0198d000-0000-7000-8000-000000000099": () => refusal(404, "task_not_found", "No such task."),
    });
    expect(await screen.findByText("This task isn't here any more.")).toBeVisible();
    expect(screen.getByRole("link", { name: "Back to Now" })).toHaveAttribute("href", "/now");
    expect(screen.queryByLabelText("Title")).toBeNull();
  });

  test("Try again: two presses send one read", async () => {
    let fail = true;
    const answer = held(() => json(200, existing));
    const { client } = await open(`/tasks/${existing.id}`, { [`GET ${path}`]: () => (fail ? json(429, { code: "too_many_requests", message: "Wait." }) : answer.handler()) });
    expect(await screen.findByText("The task could not be loaded.")).toBeVisible();
    fail = false;
    const reads = count(`GET ${path}`);
    // With no data yet the library shares a read on its way, so the requests alone cannot tell: count the reads asked for.
    const asked = vi.spyOn(client.getQueryCache().find({ queryKey: taskKeys.one(existing.id), exact: true })!, "fetch");
    pressTwice(screen.getByRole("button", { name: "Try again" }));
    answer.release();
    expect(await screen.findByLabelText("Title")).toHaveValue("Bulk trash to the curb");
    expect(count(`GET ${path}`)).toBe(reads + 1);
    expect(asked).toHaveBeenCalledTimes(1);
  });

  test("Try again, with a list that is kept but whose last read failed: two presses send one read of it", async () => {
    // The rooms were read, then a live signal's read of them failed; the task itself could not be read.
    let roomReads = 0;
    const rooms = held(() => json(200, [kitchen, garage]));
    let failTask = true;
    await open(`/tasks/${existing.id}`, {
      [`GET ${path}`]: () => (failTask ? json(429, { code: "too_many_requests", message: "Wait." }) : json(200, existing)),
      "GET /api/v1/rooms": () => {
        roomReads += 1;
        return roomReads === 1 ? json(200, [kitchen, garage]) : roomReads === 2 ? json(503, { code: "unavailable", message: "Busy." }) : rooms.handler();
      },
    });
    expect(await screen.findByText("The task could not be loaded.")).toBeVisible();
    const socket = FakeWebSocket.all[0]!;
    act(() => socket.open());
    act(() => socket.receive({ type: "rooms.changed" }));
    await waitFor(() => expect(roomReads).toBe(2));
    await new Promise((resolve) => setTimeout(resolve, 20));
    failTask = false;
    pressTwice(screen.getByRole("button", { name: "Try again" }));
    rooms.release();
    expect(await screen.findByLabelText("Title")).toHaveValue("Bulk trash to the curb");
    expect(count("GET /api/v1/rooms")).toBe(3);
  });

  test("an address that is not a task's id is a task that is not here, and nothing is asked", async () => {
    await open("/tasks/not-a-uuid");
    expect(await screen.findByText("This task isn't here any more.")).toBeVisible();
    expect(screen.queryByText("The task could not be loaded.")).toBeNull();
    expect(server.requests.some((request) => request.startsWith("GET /api/v1/tasks/"))).toBe(false);
  });

  test("a task that could not be read offers to try again", async () => {
    let fail = true;
    const { user } = await open(`/tasks/${existing.id}`, { [`GET ${path}`]: () => (fail ? json(429, { code: "too_many_requests", message: "Wait." }) : json(200, existing)) });
    expect(await screen.findByText("The task could not be loaded.")).toBeVisible();
    fail = false;
    await user.click(screen.getByRole("button", { name: "Try again" }));
    expect(await screen.findByLabelText("Title")).toHaveValue("Bulk trash to the curb");
  });
});

test("changing screen sets the page title and puts focus on the heading", async () => {
  const { user } = await open("/now", { "GET /api/v1/now": () => json(200, emptyNow(today)) });
  await screen.findByRole("heading", { level: 1, name: "Now" });
  await user.click(screen.getAllByRole("link", { name: "Add task" })[0]!);
  const heading = await screen.findByRole("heading", { level: 1, name: "New task" });
  await waitFor(() => expect(heading).toHaveFocus());
  expect(document.title).toBe("New task · Homeganizr");
});

test("the House page header offers Add task at computer size, like the other screens", async () => {
  await open("/house", {});
  await screen.findByRole("heading", { level: 1, name: "House" });
  const head = screen.getByRole("heading", { level: 1, name: "House" }).closest("main") as HTMLElement;
  expect(within(head).getByRole("link", { name: /Add task/ })).toHaveAttribute("href", "/tasks/new");
});

test("Add task from a screen comes back to that screen", async () => {
  const { user } = await open("/house", {});
  await screen.findByRole("heading", { level: 1, name: "House" });
  await user.click(screen.getAllByRole("link", { name: /Add task/ })[0]!);
  await screen.findByLabelText("Title");
  expect(screen.getByRole("link", { name: "Cancel" })).toHaveAttribute("href", "/house");
});

test("the ids of the fixtures look like the server's", () => {
  expect(id("d", 7)).toMatch(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/);
});
