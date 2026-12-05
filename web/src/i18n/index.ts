import i18next from "i18next";
import { initReactI18next, useTranslation } from "react-i18next";
import type { QueryClient } from "@tanstack/react-query";
import en from "../locales/en.json";
import fr from "../locales/fr.json";
import es from "../locales/es.json";
import { detectLanguage, isLanguage, languages, sourceLanguage, writeStoredLanguage, type Language } from "./languages";

export { isLanguage, languages, languageNames, type Language } from "./languages";

function applyDocumentLanguage(language: string) {
  document.documentElement.lang = language;
}

/**
 * Starts i18next with the three bundled catalogues. English is the fallback: a key a catalogue does not have
 * yet shows its English text. Safe to call again (tests do): it only initialises once.
 */
export function initI18n(language: Language = detectLanguage()) {
  if (i18next.isInitialized) return i18next;
  void i18next.use(initReactI18next).init({
    resources: { en: { translation: en }, fr: { translation: fr }, es: { translation: es } },
    lng: language,
    fallbackLng: sourceLanguage,
    supportedLngs: [...languages],
    nonExplicitSupportedLngs: false,
    interpolation: { escapeValue: false }, // React escapes
    returnNull: false,
    initAsync: false, // the catalogues are bundled, so the first render already has its text
  });
  applyDocumentLanguage(i18next.language);
  i18next.on("languageChanged", applyDocumentLanguage);
  return i18next;
}

/** Changes the language at once, without a reload, and remembers it on this device. */
export async function setLanguage(language: Language) {
  writeStoredLanguage(language);
  await i18next.changeLanguage(language);
}

/**
 * Server-made text (error messages, later the schedule sentence) arrives in the language the request asked for.
 * So when the language changes, every query is refetched: one rule in one place, instead of the language being
 * remembered in each query key.
 */
export function refetchOnLanguageChange(queryClient: QueryClient) {
  const refetch = () => void queryClient.invalidateQueries();
  i18next.on("languageChanged", refetch);
  return () => i18next.off("languageChanged", refetch);
}

/** The current language, as one of the offered ones. */
export function currentLanguage(): Language {
  const language = i18next.language;
  return isLanguage(language) ? language : sourceLanguage;
}

/** For components: the current language, which re-renders them when it changes. */
export function useLanguage(): Language {
  const { i18n } = useTranslation();
  return isLanguage(i18n.language) ? i18n.language : sourceLanguage;
}

export { i18next as i18n };
