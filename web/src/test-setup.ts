import "@testing-library/jest-dom/vitest";
import { beforeEach } from "vitest";
import { initI18n, setLanguage } from "./i18n";
import { storageKey } from "./i18n/languages";

// Tests run in English whatever the machine's language is, and start each test from a clean device preference.
initI18n("en");
beforeEach(async () => {
  window.localStorage.removeItem(storageKey);
  await setLanguage("en");
  window.localStorage.removeItem(storageKey);
});
