import { screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { json, mockSession, renderApp, sam } from "../../test/server";

let server: ReturnType<typeof mockSession>;
afterEach(() => {
  server.restore();
  vi.restoreAllMocks();
});

const create = "POST /api/v1/households";
const inUse = { code: "email_in_use", message: "That email already has an account." };

/** Shows the screen once it has asked whether creation is open. */
async function open(handlers: Parameters<typeof mockSession>[1] = {}, creationOpen = true) {
  server = mockSession(null, handlers, creationOpen);
  const view = renderApp("/create");
  await screen.findByLabelText("Your name");
  return view;
}

async function fill(user: ReturnType<typeof userEvent.setup>, values: { name?: string; email?: string; password?: string } = {}) {
  const { name = "Sam", email = "sam@example.com", password = "correct horse" } = values;
  if (name) await user.type(screen.getByLabelText("Your name"), name);
  if (email) await user.type(screen.getByLabelText("Email"), email);
  if (password) {
    await user.click(screen.getByLabelText("Password"));
    await user.paste(password);
  }
}

/** The Change key of the time zone line; the language line has its own, right under it. */
const zoneChange = () => screen.getAllByRole("button", { name: "Change" })[0];
const languageChange = () => screen.getAllByRole("button", { name: "Change" })[1];

const submit = (user: ReturnType<typeof userEvent.setup>) => user.click(screen.getByRole("button", { name: "Create household" }));

function browserZone(zone: string) {
  vi.spyOn(Intl.DateTimeFormat.prototype, "resolvedOptions").mockReturnValue({ timeZone: zone } as Intl.ResolvedDateTimeFormatOptions);
}

test("the screen has its heading, the intro and the sign-in link", async () => {
  await open();
  expect(screen.getByRole("heading", { level: 1, name: "Set up your household" })).toBeInTheDocument();
  expect(screen.getByText("This starts a brand-new household, with you as its first player.")).toBeInTheDocument();
  expect(screen.getByRole("link", { name: "Sign in" })).toHaveAttribute("href", "/signin");
  expect(screen.getByText(/Already have an account\?/)).toBeInTheDocument();
});

test("the fields have the right autocomplete, and the password rule is shown before typing", async () => {
  await open();
  expect(screen.getByLabelText("Your name")).toHaveAttribute("autocomplete", "name");
  expect(screen.getByLabelText("Email")).toHaveAttribute("autocomplete", "username");
  const password = screen.getByLabelText("Password");
  expect(password).toHaveAttribute("autocomplete", "new-password");
  expect(password).toHaveAccessibleDescription("At least 10 characters. Anything goes: spaces, words, whatever you'll remember.");
});

test("Show and Hide reveal the password", async () => {
  const user = userEvent.setup();
  await open();
  const password = screen.getByLabelText("Password");
  await user.click(screen.getByRole("button", { name: "Show" }));
  expect(password).toHaveAttribute("type", "text");
  expect(screen.getByRole("button", { name: "Hide" })).toHaveAttribute("aria-pressed", "true");
});

test("the pointer for people who came to join comes before the form, as its own aside", async () => {
  await open();
  const aside = screen.getByRole("complementary", { name: "Joining an existing household?" });
  expect(within(aside).getByText("Wrong screen: ask someone there to add you.")).toBeInTheDocument();
  const form = screen.getByLabelText("Your name").closest("form")!;
  expect(aside.compareDocumentPosition(form) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
  expect(aside.closest('[role="status"]')).toBeNull();
});

test("the language is a line under the time zone line, named in itself; the keys open with Change and close with Done", async () => {
  const user = userEvent.setup();
  await open();
  expect(screen.getByText("English", { selector: "b" }).closest("p")).toHaveTextContent("Language: English");
  expect(screen.queryByRole("radio", { name: "Français" })).not.toBeInTheDocument();
  const change = languageChange();
  expect(change).toHaveAttribute("aria-expanded", "false");
  await user.click(change);
  expect(change).toHaveAttribute("aria-expanded", "true");
  expect(change).toHaveTextContent("Done");
  expect(screen.getByRole("radio", { name: "English" })).toBeChecked();
  expect(screen.getByRole("radio", { name: "Français" })).toBeInTheDocument();
  expect(screen.getByRole("radio", { name: "Español" })).toBeInTheDocument();
  await user.click(change);
  expect(screen.queryByRole("radio", { name: "Français" })).not.toBeInTheDocument();
});

test("choosing a language switches the app at once and is kept as the device preference", async () => {
  const user = userEvent.setup();
  await open();
  await user.click(languageChange());
  await user.click(screen.getByRole("radio", { name: "Français" }));
  await waitFor(() => expect(window.localStorage.getItem("homeganizr.language")).toBe("fr"));
  expect(document.documentElement).toHaveAttribute("lang", "fr");
  await waitFor(() => expect(screen.getByText("Français", { selector: "b" })).toBeInTheDocument());
  window.localStorage.removeItem("homeganizr.language");
});

test("the time zone is the browser's, on one line, and the picker opens with Change and closes with Done", async () => {
  const user = userEvent.setup();
  browserZone("America/Bogota");
  await open();
  expect(screen.getByText("America/Bogota").closest("p")).toHaveTextContent("Your days follow America/Bogota");
  expect(screen.queryByRole("combobox", { name: "Time zone" })).not.toBeInTheDocument();
  const change = zoneChange();
  expect(change).toHaveAttribute("aria-expanded", "false");
  await user.click(change);
  const picker = screen.getByRole("combobox", { name: "Time zone" });
  expect(picker).toHaveValue("America/Bogota");
  expect(screen.getAllByRole("button", { name: "Done" })[0]).toHaveAttribute("aria-expanded", "true");
  await user.click(screen.getAllByRole("button", { name: "Done" })[0]);
  expect(screen.queryByRole("combobox", { name: "Time zone" })).not.toBeInTheDocument();
});

test("the choices come from the browser's list; a zone chosen is the one sent", async () => {
  const user = userEvent.setup();
  browserZone("Europe/Paris");
  vi.spyOn(Intl, "supportedValuesOf").mockReturnValue(["Asia/Tokyo", "Europe/Paris", "Pacific/Auckland"]);
  await open({ [create]: () => json(201, sam) });
  await user.click(zoneChange());
  await user.selectOptions(screen.getByRole("combobox", { name: "Time zone" }), "Pacific/Auckland");
  expect(screen.getByText("Pacific/Auckland", { selector: "b" })).toBeInTheDocument();
  await fill(user);
  await submit(user);
  await waitFor(() => expect(server.bodies[create]).toHaveLength(1));
  expect(server.bodies[create][0]).toMatchObject({ time_zone: "Pacific/Auckland" });
});

test("where the browser cannot list zones, the picker still offers the current one and UTC", async () => {
  const user = userEvent.setup();
  browserZone("Europe/Paris");
  vi.spyOn(Intl, "supportedValuesOf").mockImplementation(() => {
    throw new RangeError("unsupported");
  });
  await open();
  await user.click(zoneChange());
  const picker = screen.getByRole("combobox", { name: "Time zone" });
  expect(within(picker).getByRole("option", { name: "Europe/Paris" })).toBeInTheDocument();
  expect(within(picker).getByRole("option", { name: "UTC" })).toBeInTheDocument();
});

test("a good form is sent with the browser's zone, signs the person in and goes to Now", async () => {
  const user = userEvent.setup();
  browserZone("Europe/Paris");
  const view = await open({ [create]: () => json(201, sam) });
  await fill(user, { name: "  Sam ", email: " sam@example.com " });
  await submit(user);
  expect(await screen.findByRole("heading", { level: 1, name: "Now" })).toBeInTheDocument();
  expect(server.bodies[create]).toEqual([{ name: "Sam", email: "sam@example.com", password: "correct horse", time_zone: "Europe/Paris" }]);
  expect(view.client.getQueryData(["me"])).toEqual(sam);
});

test("an email that already has an account: the server's note with a link to sign in, announced, focus on the email", async () => {
  const user = userEvent.setup();
  await open({ [create]: () => json(409, inUse) });
  await fill(user);
  await submit(user);
  const note = (await screen.findByText(/That email already has an account\./)).closest('[role="status"]')!;
  expect(within(note as HTMLElement).getByRole("link", { name: "Sign in instead" })).toHaveAttribute("href", "/signin");
  expect(screen.getByLabelText("Email")).toHaveFocus();
});

test("an empty name is asked for without calling the server, focus on the name", async () => {
  const user = userEvent.setup();
  await open();
  await fill(user, { name: "  " });
  await submit(user);
  const note = screen.getByText("What should we call you? Add your name to start.");
  expect(note.closest('[role="status"]')).not.toBeNull();
  expect(screen.getByLabelText("Your name")).toHaveFocus();
  expect(server.requests).not.toContain(create);
});

test("a malformed email is refused before sending, focus on the email", async () => {
  const user = userEvent.setup();
  await open();
  await fill(user, { email: "sam.example.com" });
  await submit(user);
  expect(screen.getByText("That email doesn't look quite right. Check it and try again.")).toBeInTheDocument();
  expect(screen.getByLabelText("Email")).toHaveFocus();
  expect(server.requests).not.toContain(create);
});

test("a password under 10 characters is refused before sending, focus on the password", async () => {
  const user = userEvent.setup();
  await open();
  await fill(user, { password: "123456789" });
  await submit(user);
  const note = screen.getByText("That password is a bit short. Use at least 10 characters.");
  expect(note.closest('[role="status"]')).not.toBeNull();
  expect(screen.getByLabelText("Password")).toHaveFocus();
  expect(server.requests).not.toContain(create);
});

test("characters are counted as people see them: nine emoji are short, ten are enough", async () => {
  const user = userEvent.setup();
  await open({ [create]: () => json(201, sam) });
  await fill(user, { password: "😀".repeat(9) }); // 18 UTF-16 units, 9 characters
  await submit(user);
  expect(screen.getByText("That password is a bit short. Use at least 10 characters.")).toBeInTheDocument();
  expect(server.requests).not.toContain(create);
  await user.click(screen.getByLabelText("Password"));
  await user.paste("😀");
  await submit(user);
  await waitFor(() => expect(server.requests).toContain(create));
});

test("spaces and plain words are allowed in a password", async () => {
  const user = userEvent.setup();
  await open({ [create]: () => json(201, sam) });
  await fill(user, { password: "          " });
  await submit(user);
  await waitFor(() => expect(server.bodies[create]).toHaveLength(1));
});

test("an unknown time zone: the server's note, and the picker opens with focus on it", async () => {
  const user = userEvent.setup();
  const message = "That time zone is not one we know. Pick another.";
  await open({ [create]: () => json(422, { code: "invalid_time_zone", message }) });
  await fill(user);
  await submit(user);
  expect(await screen.findByText(message)).toBeInTheDocument();
  expect(await screen.findByRole("combobox", { name: "Time zone" })).toHaveFocus();
});

test.each([
  [429, "too_many_requests", "Too many tries. Wait a few minutes and try again."],
  [403, "household_creation_closed", "Households can't be created here."],
])("%i %s: the server's own message is shown, and not reported", async (status, code, message) => {
  const user = userEvent.setup();
  const reported = vi.spyOn(console, "error").mockImplementation(() => undefined);
  await open({ [create]: () => json(status, { code, message }) });
  await fill(user);
  await submit(user);
  const note = (await screen.findByText(message)).closest('[role="status"]');
  expect(note).not.toBeNull();
  expect(reported).not.toHaveBeenCalled();
});

test("a server failure shows a plain line and is reported", async () => {
  const user = userEvent.setup();
  const reported = vi.spyOn(console, "error").mockImplementation(() => undefined);
  await open({ [create]: () => json(500, { code: "internal", message: "Boom." }) });
  await fill(user);
  await submit(user);
  expect(await screen.findByText("Creating a household is not available right now. Try again in a moment.")).toBeInTheDocument();
  expect(screen.queryByText("Boom.")).not.toBeInTheDocument();
  expect(reported).toHaveBeenCalled();
});

test("when creation is closed, /create sends the person to sign-in", async () => {
  server = mockSession(null, {}, false);
  renderApp("/create");
  expect(await screen.findByRole("heading", { level: 1, name: "Welcome home" })).toBeInTheDocument();
});

test("a signed-in member visiting /create goes to Now", async () => {
  server = mockSession(sam);
  renderApp("/create");
  expect(await screen.findByRole("heading", { level: 1, name: "Now" })).toBeInTheDocument();
});

test("the sign-in screen's start link leads here", async () => {
  const user = userEvent.setup();
  server = mockSession(null);
  renderApp("/signin");
  await user.click(await screen.findByRole("link", { name: "Start a new household" }));
  expect(await screen.findByRole("heading", { level: 1, name: "Set up your household" })).toBeInTheDocument();
});
