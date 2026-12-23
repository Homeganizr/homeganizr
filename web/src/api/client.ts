import createClient from "openapi-fetch";
import { currentLanguage } from "../i18n";
import type { paths } from "./gen/schema";

export const api = createClient<paths>({
  // The same origin, written out so that it also works outside a browser tab (tests).
  baseUrl: window.location.origin,
  // Looked up at each call, so a test can replace fetch after this module is loaded.
  // The session cookie travels with every request: same origin, through the dev proxy in development.
  // `keepalive` is named again: Firefox drops a Request sent while its tab closes when only the Request carries it.
  fetch: (request) => globalThis.fetch(request, request.keepalive ? { keepalive: true } : undefined),
});

/** Every request names the current language, so server-made text comes back in it. */
api.use({
  onRequest({ request }) {
    request.headers.set("Accept-Language", currentLanguage());
    return request;
  },
});

type SessionEndedListener = {
  /** Read when each request is sent: the session it belongs to. */
  session: () => number;
  /** Told when a request is answered "not signed in", with the session the request was sent in. */
  ended: (sentIn: number) => void;
};

const sessionEndedListeners = new Set<SessionEndedListener>();
/** The session each listener said a request belongs to, noted when the request was sent. */
const sentIn = new WeakMap<Request, Map<SessionEndedListener, number>>();

/**
 * Called when any request is answered "not signed in" (the session ended), with the session the request was sent in,
 * so that the answer to a request of an older session can be told apart. Returns a function that stops listening.
 */
export function onSessionEnded(listener: SessionEndedListener): () => void {
  sessionEndedListeners.add(listener);
  return () => sessionEndedListeners.delete(listener);
}

api.use({
  onRequest({ request }) {
    sentIn.set(request, new Map([...sessionEndedListeners].map((listener) => [listener, listener.session()])));
    return request;
  },
  async onResponse({ request, response }) {
    if (response.status !== 401) return undefined;
    try {
      const body: unknown = await response.clone().json();
      if (typeof body === "object" && body !== null && "code" in body && body.code === "not_signed_in") {
        const sessions = sentIn.get(request);
        // A listener added after the request was sent has nothing to compare: the request counts as its current session's.
        sessionEndedListeners.forEach((listener) => listener.ended(sessions?.get(listener) ?? listener.session()));
      }
    } catch {
      // not the contract's error body: nothing to learn from it
    }
    return undefined;
  },
});
