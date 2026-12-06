import { act, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { confirmationRequested, json, mockSession, renderApp, sam } from "../test/server";

// One press, one request. The second press of a double click arrives before React has drawn again, so both clicks are
// sent inside one act(): nothing is redrawn between them, as in a real browser.
let server: ReturnType<typeof mockSession>;
afterEach(() => {
  server.restore();
  window.localStorage.removeItem("homeganizr.pending-language");
});

const count = (key: string) => server.requests.filter((request) => request === key).length;
const pressTwice = (button: HTMLElement) =>
  act(() => {
    button.click();
    button.click();
  });
/** Answers only when told to, so that the first request is still pending at the second press. */
function held(answer: () => Response) {
  let release: () => void = () => undefined;
  const wait = new Promise<void>((resolve) => (release = resolve));
  return { release, handler: async () => (await wait, answer()) };
}

test("requesting a confirmation email: two presses send one request", async () => {
  const user = userEvent.setup();
  const answer = held(confirmationRequested);
  server = mockSession(null, { "POST /api/v1/household-confirmations": answer.handler });
  renderApp("/create");
  await user.type(await screen.findByLabelText("Your name"), "Sam");
  await user.type(screen.getByLabelText("Email"), "sam@example.com");
  await user.click(screen.getByLabelText("Password"));
  await user.paste("correct horse");
  pressTwice(screen.getByRole("button", { name: "Create household" }));
  answer.release();
  await screen.findByRole("heading", { level: 1, name: "Check your inbox" });
  expect(count("POST /api/v1/household-confirmations")).toBe(1);
});

test("signing in: two presses send one request", async () => {
  const user = userEvent.setup();
  const answer = held(() => json(200, sam));
  server = mockSession(null, { "POST /api/v1/session": answer.handler });
  renderApp("/signin");
  await user.type(await screen.findByLabelText("Email"), "sam@example.com");
  await user.type(screen.getByLabelText("Password"), "correct horse");
  pressTwice(screen.getByRole("button", { name: "Sign in" }));
  answer.release();
  await screen.findByRole("heading", { level: 1, name: "Now" });
  expect(count("POST /api/v1/session")).toBe(1);
});

test("signing out from House: two presses send one request", async () => {
  const answer = held(() => new Response(null, { status: 204 }));
  server = mockSession(sam, { "DELETE /api/v1/session": answer.handler });
  renderApp("/house");
  await screen.findByRole("heading", { level: 1, name: "House" });
  pressTwice(within(screen.getByRole("main")).getByRole("button", { name: "Sign out" }));
  answer.release();
  await screen.findByRole("heading", { level: 1, name: "Welcome home" });
  expect(count("DELETE /api/v1/session")).toBe(1);
});

test("signing out from the rail: two presses send one request", async () => {
  const answer = held(() => new Response(null, { status: 204 }));
  server = mockSession(sam, { "DELETE /api/v1/session": answer.handler });
  renderApp("/now");
  await screen.findByRole("heading", { level: 1, name: "Now" });
  pressTwice(screen.getByRole("banner").querySelector("button") as HTMLElement);
  answer.release();
  await screen.findByRole("heading", { level: 1, name: "Welcome home" });
  expect(count("DELETE /api/v1/session")).toBe(1);
});

test("choosing a language: two presses on the same key send one request", async () => {
  const answer = held(() => json(200, { ...sam, member: { ...sam.member, language: "es" } }));
  server = mockSession(sam, { "PATCH /api/v1/me": answer.handler });
  renderApp("/house");
  await screen.findByRole("heading", { level: 1, name: "House" });
  pressTwice(screen.getByRole("radio", { name: "Español" }));
  answer.release();
  await waitFor(() => expect(count("PATCH /api/v1/me")).toBe(1));
  await new Promise((resolve) => setTimeout(resolve, 50));
  expect(count("PATCH /api/v1/me")).toBe(1);
});
