import "@testing-library/jest-dom/vitest";
import { beforeEach, vi } from "vitest";
import { FakeWebSocket } from "./test/fakeWebSocket";
import { initI18n, setLanguage } from "./i18n";
import { storageKey } from "./i18n/languages";
import { resetNewVersion } from "./live/version";

// Tests run in English whatever the machine's language is, and start each test from a clean device preference.
initI18n("en");
beforeEach(async () => {
  window.localStorage.removeItem(storageKey);
  await setLanguage("en");
  window.localStorage.removeItem(storageKey);
});

// No test reaches a network: the live connection talks to a fake that stays connecting until a test drives it.
beforeEach(() => {
  // A socket the last test stopped while connecting would hold the next connection back until it ends: end it.
  FakeWebSocket.all.filter((socket) => socket.readyState === FakeWebSocket.CONNECTING).forEach((socket) => socket.refuse());
  FakeWebSocket.all = [];
  vi.stubGlobal("WebSocket", FakeWebSocket);
});

// The new-version note lasts until a reload: each test is a fresh page.
beforeEach(() => resetNewVersion());
