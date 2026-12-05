import createClient from "openapi-fetch";
import { currentLanguage } from "../i18n";
import type { paths } from "./gen/schema";

export const api = createClient<paths>({
  // The same origin, written out so that it also works outside a browser tab (tests).
  baseUrl: window.location.origin,
  // Looked up at each call, so a test can replace fetch after this module is loaded.
  fetch: (request) => globalThis.fetch(request),
});

/** Every request names the current language, so server-made text comes back in it. */
api.use({
  onRequest({ request }) {
    request.headers.set("Accept-Language", currentLanguage());
    return request;
  },
});
