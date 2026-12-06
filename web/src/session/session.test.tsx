import { screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { json, mockSession, notSignedIn, renderApp, sam } from "../test/server";

let server: ReturnType<typeof mockSession>;
afterEach(() => server.restore());

const signInAnswer = { "POST /api/v1/session": () => json(200, sam) };

test("not signed in: a member-only screen shows sign-in, and signing in brings the person back to it", async () => {
  const user = userEvent.setup();
  server = mockSession(null, signInAnswer);
  renderApp("/tasks?room=garage");
  expect(await screen.findByRole("heading", { level: 1, name: "Welcome home" })).toBeInTheDocument();
  await user.type(screen.getByLabelText("Email"), "sam@example.com");
  await user.type(screen.getByLabelText("Password"), "correct horse");
  await user.click(screen.getByRole("button", { name: "Sign in" }));
  expect(await screen.findByRole("heading", { level: 1, name: "All tasks" })).toBeInTheDocument();
});

test("signing in from the sign-in screen itself lands on Now", async () => {
  const user = userEvent.setup();
  server = mockSession(null, signInAnswer);
  renderApp("/signin");
  await user.type(await screen.findByLabelText("Email"), "sam@example.com");
  await user.type(screen.getByLabelText("Password"), "correct horse");
  await user.click(screen.getByRole("button", { name: "Sign in" }));
  expect(await screen.findByRole("heading", { level: 1, name: "Now" })).toBeInTheDocument();
});

test("the component sheet is behind sign-in too", async () => {
  server = mockSession(null);
  renderApp("/components");
  expect(await screen.findByRole("heading", { level: 1, name: "Welcome home" })).toBeInTheDocument();
});

test("the rail shows the signed-in member's name and colour marker", async () => {
  server = mockSession(sam);
  renderApp("/now");
  expect(await screen.findByText("Signed in as Sam")).toBeInTheDocument();
  const marker = screen.getByText("S");
  expect(marker).toHaveAttribute("data-colour", "yellow");
  expect(screen.getAllByText("Sam").length).toBeGreaterThan(0);
});

test("Sign out in the rail ends the session, shows sign-in and forgets the member's data", async () => {
  const user = userEvent.setup();
  server = mockSession(sam, { "DELETE /api/v1/session": () => new Response(null, { status: 204 }) });
  const { client } = renderApp("/house");
  await screen.findByRole("heading", { level: 1, name: "House" });
  client.setQueryData(["tasks"], ["private"]);
  const rail = screen.getByRole("banner");
  await user.click(await (async () => rail.querySelector("button") as HTMLElement)());
  expect(await screen.findByRole("heading", { level: 1, name: "Welcome home" })).toBeInTheDocument();
  expect(server.requests).toContain("DELETE /api/v1/session");
  expect(client.getQueryData(["tasks"])).toBeUndefined();
  expect(client.getQueryData(["me"])).toBeNull();
});

test("Sign out on the House screen works too, and signing in again does not return to House", async () => {
  const user = userEvent.setup();
  server = mockSession(sam, { "DELETE /api/v1/session": () => new Response(null, { status: 204 }), ...signInAnswer });
  renderApp("/house");
  await screen.findByRole("heading", { level: 1, name: "House" });
  const foot = screen.getByText(/Signed in as/, { selector: "span:not(.sr-only)" });
  await user.click(foot.parentElement!.querySelector("button")!);
  await screen.findByRole("heading", { level: 1, name: "Welcome home" });
  await user.type(screen.getByLabelText("Email"), "sam@example.com");
  await user.type(screen.getByLabelText("Password"), "correct horse");
  await user.click(screen.getByRole("button", { name: "Sign in" }));
  expect(await screen.findByRole("heading", { level: 1, name: "Now" })).toBeInTheDocument();
});

test("a request answered 'not signed in' mid-session returns the person to sign-in without reporting an error", async () => {
  const user = userEvent.setup();
  const error = vi.spyOn(console, "error").mockImplementation(() => undefined);
  server = mockSession(sam, { "PATCH /api/v1/me": notSignedIn });
  renderApp("/house");
  await screen.findByRole("heading", { level: 1, name: "House" });
  await user.click(screen.getByRole("radio", { name: "Español" }));
  expect(await screen.findByRole("heading", { level: 1, name: /Welcome home|Bienvenido/ })).toBeInTheDocument();
  await waitFor(() => expect(error).not.toHaveBeenCalled());
  error.mockRestore();
});

test("if the server cannot say who is signed in, the app says so and offers to try again", async () => {
  const error = vi.spyOn(console, "error").mockImplementation(() => undefined);
  server = mockSession(sam, { "GET /api/v1/me": () => json(500, { code: "unavailable", message: "Boom." }) });
  renderApp("/now");
  expect(await screen.findByText("Could not reach the server to check who is signed in.")).toBeInTheDocument();
  expect(screen.getByRole("button", { name: "Try again" })).toBeInTheDocument();
  error.mockRestore();
});
