import { useMemo } from "react";
import { useLanguage, type Language } from "./index";

/**
 * Dates and numbers, in a language. Components never format by hand: they ask here, so a French date reads
 * as a French date. Backed by the browser's Intl.
 */

/**
 * Dates. Intl supplies the weekday and month names and the numbers; the arrangement of the parts is written here,
 * per language, so it reads exactly as the server writes it ("Saturday 12 December 2026", "dimanche 1er mars 2026",
 * "sábado 12 de diciembre de 2026"). Intl's own arrangement differs (US order in English, "1 mars", a comma after
 * the Spanish weekday). The table is typed on Language, so adding a language without its dates fails to compile.
 */
type DateParts = { weekday: string; day: string; month: string; year: string };

const dateLayouts: Record<
  Language,
  { locale: string; day: (day: number) => string; long: (p: DateParts) => string; short: (p: DateParts) => string; shortWithYear: (p: DateParts) => string }
> = {
  // en-US supplies the names: it abbreviates every month to three letters ("Sep"), as the mockups do.
  en: {
    locale: "en-US",
    day: String,
    long: (p) => `${p.weekday} ${p.day} ${p.month} ${p.year}`,
    short: (p) => `${p.weekday} ${p.day} ${p.month}`,
    shortWithYear: (p) => `${p.weekday} ${p.day} ${p.month} ${p.year}`,
  },
  fr: {
    locale: "fr",
    day: (day) => (day === 1 ? "1er" : String(day)),
    long: (p) => `${p.weekday} ${p.day} ${p.month} ${p.year}`,
    short: (p) => `${p.weekday} ${p.day} ${p.month}`,
    shortWithYear: (p) => `${p.weekday} ${p.day} ${p.month} ${p.year}`,
  },
  es: {
    locale: "es",
    day: String,
    long: (p) => `${p.weekday} ${p.day} de ${p.month} de ${p.year}`,
    short: (p) => `${p.weekday} ${p.day} ${p.month}`,
    shortWithYear: (p) => `${p.weekday} ${p.day} ${p.month} ${p.year}`,
  },
};

const namesLong: Intl.DateTimeFormatOptions = { weekday: "long", day: "numeric", month: "long", year: "numeric" };
const namesShort: Intl.DateTimeFormatOptions = { weekday: "short", day: "numeric", month: "short", year: "numeric" };
const weekday: Intl.DateTimeFormatOptions = { weekday: "long" };

const dateFormats = new Map<string, Intl.DateTimeFormat>();
function dateFormat(language: Language, name: string, options: Intl.DateTimeFormatOptions) {
  const key = `${language}:${name}`;
  let format = dateFormats.get(key);
  if (!format) {
    format = new Intl.DateTimeFormat(dateLayouts[language].locale, options);
    dateFormats.set(key, format);
  }
  return format;
}

function dateParts(language: Language, name: string, options: Intl.DateTimeFormatOptions, date: Date): DateParts {
  const found: Record<string, string> = {};
  for (const part of dateFormat(language, name, options).formatToParts(date)) found[part.type] = part.value;
  return {
    weekday: found.weekday ?? "",
    day: dateLayouts[language].day(date.getDate()),
    month: found.month ?? "",
    year: found.year ?? "",
  };
}

const numberFormats = new Map<Language, Intl.NumberFormat>();

/** "Wednesday 2 December 2026" */
export const formatLongDate = (language: Language, date: Date) =>
  dateLayouts[language].long(dateParts(language, "long", namesLong, date));
/**
 * "Wed 2 Dec"; with its year ("Fri 1 Jan 2027") when `thisYear` is given and the date is in another year, so that a
 * date is never mistaken for the same day of the current year.
 */
export function formatShortDate(language: Language, date: Date, thisYear?: number) {
  const parts = dateParts(language, "short", namesShort, date);
  return thisYear !== undefined && date.getFullYear() !== thisYear ? dateLayouts[language].shortWithYear(parts) : dateLayouts[language].short(parts);
}
/** "Wednesday" */
export const formatWeekday = (language: Language, date: Date) => dateFormat(language, "weekday", weekday).format(date);
/**
 * A calendar day as the server writes it ("2026-12-12") as that day in the local calendar, so that no time zone shifts
 * it. The formatters above take it.
 */
export function parseDay(day: string): Date {
  const [year, month, date] = day.split("-").map(Number);
  return new Date(year!, month! - 1, date!);
}
/** "1,234.5" */
export function formatNumber(language: Language, value: number) {
  let format = numberFormats.get(language);
  if (!format) {
    format = new Intl.NumberFormat(language);
    numberFormats.set(language, format);
  }
  return format.format(value);
}

/** The formatters bound to the current language; components using it re-render when the language changes. */
export function useFormat() {
  const language = useLanguage();
  return useMemo(
    () => ({
      longDate: (date: Date) => formatLongDate(language, date),
      shortDate: (date: Date) => formatShortDate(language, date),
      /** The same, for a day as the server writes it ("2026-12-12"). */
      longDay: (day: string) => formatLongDate(language, parseDay(day)),
      /** With its year when it is not in the year of `today` (the household's day, as the server writes it). */
      shortDay: (day: string, today?: string) => formatShortDate(language, parseDay(day), today ? parseDay(today).getFullYear() : undefined),
      weekdayOfDay: (day: string) => formatWeekday(language, parseDay(day)),
      weekday: (date: Date) => formatWeekday(language, date),
      number: (value: number) => formatNumber(language, value),
    }),
    [language],
  );
}
