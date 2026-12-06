import { render, screen } from "@testing-library/react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { Health } from "./Health";

const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

let fetchSpy: ReturnType<typeof vi.spyOn>;
beforeEach(() => {
  fetchSpy = vi.spyOn(globalThis, "fetch");
});
afterEach(() => fetchSpy.mockRestore());

function show() {
  render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <Health />
    </QueryClientProvider>,
  );
}

test("shows the status and version", async () => {
  fetchSpy.mockResolvedValue(json(200, { status: "ok", version: "1.2.3" }));
  show();
  expect(await screen.findByText("Server: ok (version 1.2.3)")).toBeInTheDocument();
});

test("never shows the browser's own error text", async () => {
  fetchSpy.mockRejectedValue(new TypeError("Failed to fetch"));
  show();
  expect(await screen.findByText("The server gave no answer.")).toBeInTheDocument();
  expect(screen.queryByText(/Failed to fetch/)).not.toBeInTheDocument();
});

test("shows the server's own message, which is already in our language", async () => {
  fetchSpy.mockResolvedValue(json(503, { code: "down", message: "Database is starting." }));
  show();
  expect(await screen.findByText("Server unavailable: Database is starting.")).toBeInTheDocument();
});
