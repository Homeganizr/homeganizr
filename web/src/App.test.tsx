import { screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { mockSession, renderApp, sam } from "./test/server";

let server: ReturnType<typeof mockSession>;
beforeEach(() => {
  server = mockSession(sam);
});
afterEach(() => server.restore());

/** Shows the screen once the app knows who is signed in. */
async function renderAt(path: string) {
  renderApp(path);
  await screen.findByRole("navigation", { name: "Main" });
}

test.each([
  ["/now", "Now"],
  ["/upcoming", "Upcoming"],
  ["/tasks", "All tasks"],
  ["/house", "House"],
  ["/tasks/new", "New task"],
  ["/tasks/abc", "Task editor"],
])("%s shows its heading", async (path, heading) => {
  await renderAt(path);
  expect(await screen.findByRole("heading", { level: 1, name: heading })).toBeInTheDocument();
});

test("the root redirects to Now", async () => {
  await renderAt("/");
  expect(await screen.findByRole("heading", { level: 1, name: "Now" })).toBeInTheDocument();
});

test("the main navigation marks the current screen", async () => {
  await renderAt("/upcoming");
  const nav = screen.getByRole("navigation", { name: "Main" });
  expect(nav.querySelector('[aria-current="page"]')).toHaveTextContent("Upcoming");
});

test("the document title follows the page heading", async () => {
  const user = userEvent.setup();
  await renderAt("/now");
  expect(document.title).toBe("Now · Homeganizr");
  await user.click(screen.getByRole("link", { name: "All tasks" }));
  expect(document.title).toBe("All tasks · Homeganizr");
});

test("focus moves to the page heading when the route changes, not on first load", async () => {
  const user = userEvent.setup();
  await renderAt("/now");
  expect(screen.getByRole("heading", { level: 1 })).not.toHaveFocus();
  await user.click(screen.getByRole("link", { name: "Upcoming" }));
  expect(screen.getByRole("heading", { level: 1, name: "Upcoming" })).toHaveFocus();
});

test("a skip link comes first and moves focus to the main content", async () => {
  const user = userEvent.setup();
  await renderAt("/now");
  await user.tab();
  const skip = screen.getByRole("link", { name: "Skip to content" });
  expect(skip).toHaveFocus();
  await user.keyboard("{Enter}");
  expect(screen.getByRole("main")).toHaveFocus();
});

test("tab order on the phone: logo, House, the page, then the navigation keys", async () => {
  const user = userEvent.setup();
  await renderAt("/tasks/new");
  const order: string[] = [];
  for (let i = 0; i < 8; i++) {
    await user.tab();
    order.push(document.activeElement?.textContent?.trim() ?? "");
  }
  const at = (text: string) => order.findIndex((t) => t.includes(text));
  expect(at("House")).toBeGreaterThan(-1);
  expect(at("Back")).toBeGreaterThan(at("House"));
  expect(at("Now")).toBeGreaterThan(at("Back"));
});

test("the shell asks the server only who is signed in", async () => {
  await renderAt("/now");
  expect(server.requests).toEqual(["GET /api/v1/me"]);
});

test("the editor uses the plain page title with a Back key", async () => {
  await renderAt("/tasks/new");
  expect(screen.getByRole("link", { name: /Back/ })).toHaveAttribute("href", "/tasks");
});
