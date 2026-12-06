import { readFileSync } from "node:fs";
import { screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { i18n } from "../../i18n";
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

test("Show and Hide reveal the password; the key names the field and says what it will do, and is not also a toggle", async () => {
  const user = userEvent.setup();
  await open();
  const password = screen.getByLabelText("Password");
  const key = screen.getByRole("button", { name: "Show password" });
  expect(key).toHaveTextContent("Show");
  expect(key).not.toHaveAttribute("aria-pressed");
  await user.click(key);
  expect(password).toHaveAttribute("type", "text");
  const hide = screen.getByRole("button", { name: "Hide password" });
  expect(hide).toHaveTextContent("Hide");
  expect(hide).not.toHaveAttribute("aria-pressed");
});

test("the pointer for people who came to join comes before the form, as its own aside", async () => {
  await open();
  const aside = screen.getByRole("complementary", { name: "Joining an existing household?" });
  expect(within(aside).getByText("Wrong screen: ask someone there to add you.")).toBeInTheDocument();
  const form = screen.getByLabelText("Your name").closest("form")!;
  expect(aside.compareDocumentPosition(form) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
  expect(aside.closest('[role="alert"]')).toBeNull();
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

test("the time zone line shows the city only, so that it never wraps; the picker lists the full names", async () => {
  const user = userEvent.setup();
  browserZone("America/Argentina/Buenos_Aires");
  await open();
  expect(screen.getByText("Buenos Aires", { selector: "b" }).closest("p")).toHaveTextContent("Your days follow Buenos Aires");
  expect(screen.queryByText(/Argentina/)).not.toBeInTheDocument();
  await user.click(zoneChange());
  expect(screen.getByRole("combobox", { name: "Time zone" })).toHaveValue("America/Argentina/Buenos_Aires");
});

test("the time zone is the browser's, on one line, and the picker opens with Change and closes with Done", async () => {
  const user = userEvent.setup();
  browserZone("America/Bogota");
  await open();
  expect(screen.getByText("Bogota").closest("p")).toHaveTextContent("Your days follow Bogota");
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
  expect(screen.getByText("Auckland", { selector: "b" })).toBeInTheDocument();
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
  const note = (await screen.findByText(/That email already has an account\./)).closest('[role="alert"]')!;
  expect(within(note as HTMLElement).getByRole("link", { name: "Sign in instead." })).toHaveAttribute("href", "/signin");
  expect(screen.getByLabelText("Email")).toHaveFocus();
});

test("an empty name is asked for without calling the server, focus on the name", async () => {
  const user = userEvent.setup();
  await open();
  await fill(user, { name: "  " });
  await submit(user);
  const note = screen.getByText("What should we call you? Add your name to start.");
  expect(note.closest('[role="alert"]')).not.toBeNull();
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
  expect(note.closest('[role="alert"]')).not.toBeNull();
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

test("the name is limited to 80 characters counted as code points: 80 emoji fit, the 81st does not", async () => {
  const user = userEvent.setup();
  await open({ [create]: () => json(201, sam) });
  const name = screen.getByLabelText("Your name") as HTMLInputElement;
  expect(name).not.toHaveAttribute("maxlength"); // that counts UTF-16 units, which would stop 80 emoji at 40
  await user.click(name);
  await user.paste("😀".repeat(79));
  await user.paste("😀😀");
  expect([...name.value]).toHaveLength(80);
  expect(name.value).toBe("😀".repeat(80));
  await user.type(name, "x");
  expect(name.value).toBe("😀".repeat(80));
  await user.type(screen.getByLabelText("Email"), "sam@example.com");
  await user.click(screen.getByLabelText("Password"));
  await user.paste("correct horse");
  await submit(user);
  await waitFor(() => expect(server.bodies[create]).toHaveLength(1));
  expect((server.bodies[create][0] as { name: string }).name).toBe("😀".repeat(80));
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
  ["Europe/Kiev", "Kyiv", "Europe/Kyiv"],
  ["Asia/Calcutta", "Kolkata", "Asia/Kolkata"],
])("a browser reporting %s: the line says %s and the household is made in %s", async (reported, city, current) => {
  const user = userEvent.setup();
  browserZone(reported);
  await open({ [create]: () => json(201, sam) });
  expect(screen.getByText(city)).toBeInTheDocument();
  await fill(user);
  await submit(user);
  await waitFor(() => expect(server.bodies[create]).toHaveLength(1));
  expect(server.bodies[create][0]).toMatchObject({ time_zone: current });
});

test("a server that does not know the current name is asked again with the name the browser reported", async () => {
  const user = userEvent.setup();
  browserZone("Europe/Kiev");
  let calls = 0;
  await open({
    [create]: () => (++calls === 1 ? json(422, { code: "invalid_time_zone", message: "unknown zone" }) : json(201, sam)),
  });
  await fill(user);
  await submit(user);
  await waitFor(() => expect(server.bodies[create]).toHaveLength(2));
  expect(server.bodies[create].map((body) => (body as { time_zone: string }).time_zone)).toEqual(["Europe/Kyiv", "Europe/Kiev"]);
  expect(screen.queryByText("unknown zone")).not.toBeInTheDocument();
});

test.each([[429, "too_many_requests", "Too many tries. Wait a few minutes and try again."]])("%i %s: the server's own message is shown, and not reported", async (status, code, message) => {
  const user = userEvent.setup();
  const reported = vi.spyOn(console, "error").mockImplementation(() => undefined);
  await open({ [create]: () => json(status, { code, message }) });
  await fill(user);
  await submit(user);
  const note = (await screen.findByText(message)).closest('[role="alert"]');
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

test("Change on the time zone line moves focus into the picker it reveals, and Done puts it back on the key", async () => {
  const user = userEvent.setup();
  await open();
  const change = zoneChange();
  await user.click(change);
  expect(screen.getByRole("combobox", { name: "Time zone" })).toHaveFocus();
  expect(change).toHaveAttribute("aria-controls", screen.getByRole("combobox", { name: "Time zone" }).closest("div")!.id);
  await user.click(screen.getAllByRole("button", { name: "Done" })[0]);
  expect(screen.queryByRole("combobox", { name: "Time zone" })).not.toBeInTheDocument();
  expect(zoneChange()).toHaveFocus();
});

test("Change on the language line moves focus to the chosen language key, and Done puts it back on the key", async () => {
  const user = userEvent.setup();
  await open();
  await user.click(languageChange());
  expect(screen.getByRole("radio", { name: "English" })).toHaveFocus();
  await user.click(screen.getAllByRole("button", { name: "Done" })[0]);
  expect(screen.queryByRole("radio", { name: "Français" })).not.toBeInTheDocument();
  expect(languageChange()).toHaveFocus();
});

test("the Change and Done keys stay small keys, with a 44px touch target reaching into the gaps, so the form is no taller", () => {
  const css = readFileSync("src/screens/CreateHousehold/CreateHouseholdScreen.module.css", "utf8");
  const rule = /\.tz > button::after \{([^}]*)\}/.exec(css)?.[1] ?? "";
  // 34px (a small key) plus 5px each side, measured from inside the 2px border
  expect(rule).toMatch(/position:\s*absolute/);
  expect(rule).toMatch(/inset:\s*-7px 0/);
  expect(css).not.toMatch(/\.tz > button \{[^}]*(min-height|margin)/);
});

describe("a note follows the language", () => {
  afterEach(async () => {
    await i18n.changeLanguage("en");
    window.localStorage.removeItem("homeganizr.language");
  });

  test("a note about a mistake is shown again in the new language", async () => {
    const user = userEvent.setup();
    await open();
    await fill(user, { password: "123456789" });
    await submit(user);
    expect(screen.getByText("That password is a bit short. Use at least 10 characters.")).toBeInTheDocument();
    await user.click(languageChange());
    await user.click(screen.getByRole("radio", { name: "Français" }));
    const french = i18n.t("screens.create.passwordShort", { lng: "fr" });
    expect(french).not.toBe(i18n.t("screens.create.passwordShort", { lng: "en" }));
    expect(await screen.findByText(french)).toBeInTheDocument();
    expect(screen.queryByText("That password is a bit short. Use at least 10 characters.")).not.toBeInTheDocument();
  });

  test("a sentence the server wrote cannot be put in the new language, so it is dropped", async () => {
    const user = userEvent.setup();
    await open({ [create]: () => json(409, inUse) });
    await fill(user);
    await submit(user);
    expect(await screen.findByText(/That email already has an account\./)).toBeInTheDocument();
    await user.click(languageChange());
    await user.click(screen.getByRole("radio", { name: "Español" }));
    await waitFor(() => expect(screen.queryByText(/That email already has an account\./)).not.toBeInTheDocument());
    expect(screen.queryByRole("link", { name: /Sign in instead/ })).not.toBeInTheDocument();
  });
});

test("the same mistake twice is announced twice: the note is drawn again, and the field says why it is wrong", async () => {
  const user = userEvent.setup();
  await open();
  await fill(user, { name: "  " });
  await submit(user);
  const first = screen.getByText("What should we call you? Add your name to start.");
  const name = screen.getByLabelText("Your name");
  expect(name).toHaveAttribute("aria-invalid", "true");
  expect(name).toHaveAccessibleDescription("What should we call you? Add your name to start.");
  await submit(user);
  const second = screen.getByText("What should we call you? Add your name to start.");
  expect(second).not.toBe(first);
  expect(first).not.toBeInTheDocument();
  // the email, which is fine, is not marked
  expect(screen.getByLabelText("Email")).not.toHaveAttribute("aria-invalid");
});

test("the marks go when the form is sent again", async () => {
  const user = userEvent.setup();
  await open({ [create]: () => json(201, sam) });
  await fill(user, { name: "  " });
  await submit(user);
  const name = screen.getByLabelText("Your name");
  expect(name).toHaveAttribute("aria-invalid", "true");
  await user.type(name, "Sam");
  await submit(user);
  expect(name).not.toHaveAttribute("aria-invalid");
});

test("the server refuses a password the screen accepted: its note, and focus on the password", async () => {
  const user = userEvent.setup();
  const message = "That password is too short.";
  await open({ [create]: () => json(422, { code: "password_too_short", message }) });
  await fill(user);
  await submit(user);
  expect(await screen.findByText(message)).toBeInTheDocument();
  const password = screen.getByLabelText("Password");
  expect(password).toHaveFocus();
  expect(password).toHaveAttribute("aria-invalid", "true");
  expect(password).toHaveAccessibleDescription(expect.stringContaining(message));
});

test.each([
  ["invalid_name", "Your name", "Names can't be only spaces."],
  ["invalid_email", "Email", "That email doesn't look like an email address."],
])("the server refuses what the screen accepted, %s: its note, and focus on the field", async (code, label, message) => {
  const user = userEvent.setup();
  await open({ [create]: () => json(422, { code, message }) });
  await fill(user);
  await submit(user);
  expect(await screen.findByText(message)).toBeInTheDocument();
  const field = screen.getByLabelText(label);
  expect(field).toHaveFocus();
  expect(field).toHaveAttribute("aria-invalid", "true");
  expect(field).toHaveAccessibleDescription(message);
});

test("a request the browser says came from another site is refused with the server's note, and not reported", async () => {
  const user = userEvent.setup();
  const reported = vi.spyOn(console, "error").mockImplementation(() => undefined);
  const message = "That request came from another site.";
  await open({ [create]: () => json(403, { code: "cross_origin", message }) });
  await fill(user);
  await submit(user);
  expect(await screen.findByText(message)).toBeInTheDocument();
  expect(screen.getByLabelText("Your name")).toBeInTheDocument();
  expect(reported).not.toHaveBeenCalled();
});

test("an unknown time zone also marks the picker", async () => {
  const user = userEvent.setup();
  const message = "That time zone is not one we know. Pick another.";
  await open({ [create]: () => json(422, { code: "invalid_time_zone", message }) });
  await fill(user);
  await submit(user);
  const picker = await screen.findByRole("combobox", { name: "Time zone" });
  expect(picker).toHaveAttribute("aria-invalid", "true");
  expect(picker).toHaveAccessibleDescription(message);
});

test("creation closed while the form was open: the person is sent to sign-in", async () => {
  const user = userEvent.setup();
  let creationOpen = true;
  await open({
    "GET /api/v1/household-creation": () => json(200, { open: creationOpen }),
    [create]: () => {
      creationOpen = false;
      return json(403, { code: "household_creation_closed", message: "Households can't be created here." });
    },
  });
  await fill(user);
  await submit(user);
  expect(await screen.findByRole("heading", { level: 1, name: "Welcome home" })).toBeInTheDocument();
  expect(screen.queryByLabelText("Your name")).not.toBeInTheDocument();
});

test("while the request is pending the key keeps keyboard focus, says it is unavailable, and a second press asks nothing more", async () => {
  const user = userEvent.setup();
  let release: () => void = () => undefined;
  const held = new Promise<void>((resolve) => (release = resolve));
  await open({ [create]: async () => (await held, json(201, sam)) });
  await fill(user);
  const key = screen.getByRole("button", { name: "Create household" });
  key.focus();
  await user.keyboard("{Enter}");
  await waitFor(() => expect(key).toHaveAttribute("aria-disabled", "true"));
  expect(key).not.toBeDisabled();
  expect(key).toHaveFocus();
  await user.keyboard("{Enter}");
  await user.click(key);
  release();
  await waitFor(() => expect(server.bodies[create]).toHaveLength(1));
});

test("a name with no visible character gets the screen's own note, without asking the server", async () => {
  const user = userEvent.setup();
  await open();
  for (const invisible of ["​​", "‍", "⁠﻿", "  "]) {
    const name = screen.getByLabelText("Your name");
    await user.clear(name);
    await user.type(name, invisible);
    await user.type(screen.getByLabelText("Email"), "{Control>}a{/Control}sam@example.com");
    await user.click(screen.getByLabelText("Password"));
    await user.paste("correct horse");
    await submit(user);
    expect(await screen.findByText("What should we call you? Add your name to start.")).toBeInTheDocument();
  }
  expect(server.requests).not.toContain("POST /api/v1/households");
});
