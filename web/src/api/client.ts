import createClient from "openapi-fetch";
import { currentLanguage } from "../i18n";
import type { paths } from "./gen/schema";

export const api = createClient<paths>({
  // The same origin, written out so that it also works outside a browser tab (tests).
  baseUrl: window.location.origin,
  // Looked up at each call, so a test can replace fetch after this module is loaded.
  // The session cookie travels with every request: same origin, through the dev proxy in development.
  fetch: (request) => globalThis.fetch(request),
});

/** Every request names the current language, so server-made text comes back in it. */
api.use({
  onRequest({ request }) {
    request.headers.set("Accept-Language", currentLanguage());
    return request;
  },
});

const sessionEndedListeners = new Set<() => void>();

/** Called when any request is answered "not signed in" (the session ended). Returns a function that stops listening. */
export function onSessionEnded(listener: () => void): () => void {
  sessionEndedListeners.add(listener);
  return () => sessionEndedListeners.delete(listener);
}

api.use({
  async onResponse({ response }) {
    if (response.status !== 401) return undefined;
    try {
      const body: unknown = await response.clone().json();
      if (typeof body === "object" && body !== null && "code" in body && body.code === "not_signed_in") {
        sessionEndedListeners.forEach((listener) => listener());
      }
    } catch {
      // not the contract's error body: nothing to learn from it
    }
    return undefined;
  },
});
