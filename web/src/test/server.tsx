import { render } from "@testing-library/react";
import { QueryClientProvider } from "@tanstack/react-query";
import { MemoryRouter } from "react-router";
import { vi } from "vitest";
import { App } from "../App";
import type { components } from "../api/gen/schema";
import { createQueryClient } from "../lib/query-client";

export type Me = components["schemas"]["Me"];

export const sam: Me = {
  member: { id: "0198a000-0000-7000-8000-000000000001", name: "Sam", email: "sam@example.com", colour: "yellow", language: "en", owner: true },
  household: { id: "0198a000-0000-7000-8000-000000000002", time_zone: "Europe/Paris" },
};

export const json = (status: number, body: unknown, headers: Record<string, string> = {}) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json", ...headers } });

export const notSignedIn = () => json(401, { code: "not_signed_in", message: "Sign in first." });

type Handler = (request: Request) => Response | Promise<Response>;

/**
 * Stands in for the server: `handlers` maps "METHOD /path" to an answer. Anything not listed answers 404.
 * `requests` lists what was asked, as "METHOD /path".
 */
export function mockServer(handlers: Record<string, Handler>) {
  const requests: string[] = [];
  const bodies: Record<string, unknown[]> = {};
  const spy = vi.spyOn(globalThis, "fetch").mockImplementation(async (input) => {
    const request = input as Request;
    const key = `${request.method} ${new URL(request.url).pathname}`;
    requests.push(key);
    if (request.method !== "GET") (bodies[key] ??= []).push(await request.clone().json().catch(() => null));
    const handler = handlers[key];
    return handler ? handler(request) : json(404, { code: "not_found", message: "Not found." });
  });
  return { requests, bodies, restore: () => spy.mockRestore() };
}

/** A server where `me` is signed in (or nobody is, with null) and household creation is open or not. */
export function mockSession(me: Me | null, extra: Record<string, Handler> = {}, creationOpen = true) {
  return mockServer({
    "GET /api/v1/me": () => (me ? json(200, me) : notSignedIn()),
    "GET /api/v1/household-creation": () => json(200, { open: creationOpen }),
    ...extra,
  });
}

export function renderApp(path: string) {
  const client = createQueryClient({ defaultOptions: { queries: { retry: false } } });
  const view = render(
    <QueryClientProvider client={client}>
      <MemoryRouter initialEntries={[path]}>
        <App />
      </MemoryRouter>
    </QueryClientProvider>,
  );
  return { client, ...view };
}
