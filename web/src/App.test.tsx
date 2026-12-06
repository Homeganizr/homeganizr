import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { QueryClientProvider } from "@tanstack/react-query";
import { MemoryRouter } from "react-router";
import { App } from "./App";
import { createQueryClient } from "./lib/query-client";

function renderAt(path: string) {
  render(
    <QueryClientProvider client={createQueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <MemoryRouter initialEntries={[path]}>
        <App />
      </MemoryRouter>
    </QueryClientProvider>,
  );
}

test.each([
  ["/now", "Now"],
  ["/upcoming", "Upcoming"],
  ["/tasks", "All tasks"],
  ["/house", "House"],
  ["/tasks/new", "New task"],
  ["/tasks/abc", "Task editor"],
  ["/signin", "Sign in"],
])("%s shows its heading", (path, heading) => {
  renderAt(path);
  expect(screen.getByRole("heading", { level: 1, name: heading })).toBeInTheDocument();
});

test("the root redirects to Now", () => {
  renderAt("/");
  expect(screen.getByRole("heading", { level: 1, name: "Now" })).toBeInTheDocument();
});

test("the main navigation marks the current screen", () => {
  renderAt("/upcoming");
  const nav = screen.getByRole("navigation", { name: "Main" });
  expect(nav.querySelector('[aria-current="page"]')).toHaveTextContent("Upcoming");
});

test("the document title follows the page heading", async () => {
  const user = userEvent.setup();
  renderAt("/now");
  expect(document.title).toBe("Now · Homeganizr");
  await user.click(screen.getByRole("link", { name: "All tasks" }));
  expect(document.title).toBe("All tasks · Homeganizr");
});

test("focus moves to the page heading when the route changes, not on first load", async () => {
  const user = userEvent.setup();
  renderAt("/now");
  expect(screen.getByRole("heading", { level: 1 })).not.toHaveFocus();
  await user.click(screen.getByRole("link", { name: "Upcoming" }));
  expect(screen.getByRole("heading", { level: 1, name: "Upcoming" })).toHaveFocus();
});

test("a skip link comes first and moves focus to the main content", async () => {
  const user = userEvent.setup();
  renderAt("/now");
  await user.tab();
  const skip = screen.getByRole("link", { name: "Skip to content" });
  expect(skip).toHaveFocus();
  await user.keyboard("{Enter}");
  expect(screen.getByRole("main")).toHaveFocus();
});

test("tab order on the phone: logo, House, the page, then the navigation keys", async () => {
  const user = userEvent.setup();
  renderAt("/tasks/new");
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

test("the shell makes no call to the server", () => {
  const fetchSpy = vi.spyOn(globalThis, "fetch");
  renderAt("/now");
  expect(fetchSpy).not.toHaveBeenCalled();
  fetchSpy.mockRestore();
});

test("the editor uses the plain page title with a Back key", () => {
  renderAt("/tasks/new");
  expect(screen.getByRole("link", { name: /Back/ })).toHaveAttribute("href", "/tasks");
});
