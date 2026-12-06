/**
 * The languages the app is offered in, and how one is chosen.
 * Pure functions only: nothing here touches i18next, so it can be tested on its own.
 */

export const languages = ["en", "fr", "es"] as const;
export type Language = (typeof languages)[number];

/** English is the source language and the fallback for any text a catalogue does not have yet. */
export const sourceLanguage: Language = "en";

/** Each language is named in itself, so a person can find theirs whatever language is showing. */
export const languageNames: Record<Language, string> = {
  en: "English",
  fr: "Français",
  es: "Español",
};

/** Device preference until members exist; later the member's saved choice replaces it. */
export const storageKey = "homeganizr.language";

export function isLanguage(value: unknown): value is Language {
  return typeof value === "string" && (languages as readonly string[]).includes(value);
}

/** The saved choice, or null. Never throws: storage can be blocked, full or missing. */
export function readStoredLanguage(): Language | null {
  try {
    const value = window.localStorage.getItem(storageKey);
    return isLanguage(value) ? value : null;
  } catch {
    return null;
  }
}

/** Remembers the choice. Returns false, without throwing, when storage is unavailable. */
export function writeStoredLanguage(language: Language): boolean {
  try {
    window.localStorage.setItem(storageKey, language);
    return true;
  } catch {
    return false;
  }
}

/** The first of the browser's languages (in the person's order of preference) that the app offers. */
export function matchBrowserLanguage(preferred: readonly string[]): Language | null {
  for (const tag of preferred) {
    const primary = tag.trim().toLowerCase().split(/[-_]/)[0];
    if (isLanguage(primary)) return primary;
  }
  return null;
}

function browserLanguages(): readonly string[] {
  if (typeof navigator === "undefined") return [];
  if (navigator.languages?.length) return navigator.languages;
  return navigator.language ? [navigator.language] : [];
}

/** The saved choice if any; otherwise the best match among the browser's languages; otherwise English. */
export function detectLanguage(): Language {
  return readStoredLanguage() ?? matchBrowserLanguage(browserLanguages()) ?? sourceLanguage;
}
