import { render, screen } from "@testing-library/react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { MemoryRouter } from "react-router";
import { App } from "./App";

function renderAt(path: string) {
  render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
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
