import { screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { json, mockSession, renderApp, sam } from "../../test/server";

let server: ReturnType<typeof mockSession>;
afterEach(() => server.restore());

async function fillIn(user: ReturnType<typeof userEvent.setup>, email = "sam@example.com", password = "correct horse") {
  if (email) await user.type(screen.getByLabelText("Email"), email);
  if (password) await user.type(screen.getByLabelText("Password"), password);
  await user.click(screen.getByRole("button", { name: "Sign in" }));
}

test("the form has the right autocomplete so a password manager can fill it", async () => {
  server = mockSession(null);
  renderApp("/signin");
  expect(await screen.findByLabelText("Email")).toHaveAttribute("autocomplete", "username");
  expect(screen.getByLabelText("Password")).toHaveAttribute("autocomplete", "current-password");
});

test("Show and Hide reveal the password", async () => {
  const user = userEvent.setup();
  server = mockSession(null);
  renderApp("/signin");
  const password = await screen.findByLabelText("Password");
  expect(password).toHaveAttribute("type", "password");
  await user.click(screen.getByRole("button", { name: "Show" }));
  expect(password).toHaveAttribute("type", "text");
  expect(screen.getByRole("button", { name: "Hide" })).toHaveAttribute("aria-pressed", "true");
});

test("wrong credentials: the server's neutral note appears in the live region and focus returns to the email", async () => {
  const user = userEvent.setup();
  const message = "That email and password don't go together. Check them and try again.";
  server = mockSession(null, { "POST /api/v1/session": () => json(401, { code: "invalid_credentials", message }) });
  renderApp("/signin");
  await screen.findByLabelText("Email");
  await fillIn(user);
  const note = await screen.findByText(message);
  expect(note.closest('[role="status"]')).not.toBeNull();
  expect(screen.getByLabelText("Email")).toHaveFocus();
  expect(server.bodies["POST /api/v1/session"]).toEqual([{ email: "sam@example.com", password: "correct horse" }]);
});

test("too many tries: the server's note is shown", async () => {
  const user = userEvent.setup();
  const message = "Too many tries. Wait a few minutes and try again.";
  server = mockSession(null, { "POST /api/v1/session": () => json(429, { code: "too_many_attempts", message }, { "Retry-After": "300" }) });
  renderApp("/signin");
  await screen.findByLabelText("Email");
  await fillIn(user);
  expect(await screen.findByText(message)).toBeInTheDocument();
});

test("a missing email or password is asked for without calling the server", async () => {
  const user = userEvent.setup();
  server = mockSession(null);
  renderApp("/signin");
  await screen.findByLabelText("Email");
  await fillIn(user, "sam@example.com", "");
  expect(await screen.findByText("Enter your email and your password.")).toBeInTheDocument();
  expect(screen.getByLabelText("Password")).toHaveFocus();
  expect(server.requests).not.toContain("POST /api/v1/session");
});

test("a server failure shows a plain line, not the browser's error text", async () => {
  const user = userEvent.setup();
  const error = vi.spyOn(console, "error").mockImplementation(() => undefined);
  server = mockSession(null, { "POST /api/v1/session": () => json(500, { code: "unavailable", message: "Boom." }) });
  renderApp("/signin");
  await screen.findByLabelText("Email");
  await fillIn(user);
  expect(await screen.findByText("Sign-in is not available right now. Try again in a moment.")).toBeInTheDocument();
  error.mockRestore();
});

test("the line to start a household is shown only when creation is open, and goes to /create", async () => {
  server = mockSession(null, {}, true);
  renderApp("/signin");
  expect(await screen.findByRole("link", { name: "Start a new household" })).toHaveAttribute("href", "/create");
});

test("the line to start a household is hidden when creation is closed", async () => {
  server = mockSession(null, {}, false);
  renderApp("/signin");
  await screen.findByLabelText("Email");
  await waitFor(() => expect(server.requests).toContain("GET /api/v1/household-creation"));
  expect(screen.queryByRole("link", { name: "Start a new household" })).not.toBeInTheDocument();
});

test("the line to start a household is hidden when the server cannot say", async () => {
  const error = vi.spyOn(console, "error").mockImplementation(() => undefined);
  server = mockSession(null, { "GET /api/v1/household-creation": () => json(500, { code: "unavailable", message: "Boom." }) });
  renderApp("/signin");
  await screen.findByLabelText("Email");
  expect(screen.queryByRole("link", { name: "Start a new household" })).not.toBeInTheDocument();
  error.mockRestore();
});

test("signed in already, the sign-in screen sends the person to Now", async () => {
  server = mockSession(sam);
  renderApp("/signin");
  expect(await screen.findByRole("heading", { level: 1, name: "Now" })).toBeInTheDocument();
});
