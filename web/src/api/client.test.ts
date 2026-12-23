import { afterEach, describe, expect, it, vi } from "vitest";
import { api } from "./client";

afterEach(() => vi.unstubAllGlobals());

describe("requests that must outlive the page", () => {
  it("names keepalive to fetch again, for Firefox closing a tab", async () => {
    const fetch = vi.fn<typeof globalThis.fetch>(() => Promise.resolve(new Response(null, { status: 204 })));
    vi.stubGlobal("fetch", fetch);

    await api.DELETE("/api/v1/session", { keepalive: true });
    await api.DELETE("/api/v1/session");

    expect(fetch.mock.calls.map(([, init]) => init)).toEqual([{ keepalive: true }, undefined]);
  });
});
