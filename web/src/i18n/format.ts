import { useMemo } from "react";
import type { components } from "../api/gen/schema";
import { i18n, useLanguage, type Language } from "./index";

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
  { locale: string; day: (day: number) => string; dayOrdinal: (day: number) => string; long: (p: DateParts) => string; short: (p: DateParts) => string; shortWithYear: (p: DateParts) => string; dayMonth: (p: DateParts) => string; dayMonthYear: (p: DateParts) => string }
> = {
  // en-US supplies the names: it abbreviates every month to three letters ("Sep"), as the mockups do.
  en: {
    locale: "en-US",
    day: String,
    dayOrdinal: (day) => `${day}${day % 100 >= 11 && day % 100 <= 13 ? "th" : ({ 1: "st", 2: "nd", 3: "rd" } as Record<number, string>)[day % 10] ?? "th"}`,
    long: (p) => `${p.weekday} ${p.day} ${p.month} ${p.year}`,
    short: (p) => `${p.weekday} ${p.day} ${p.month}`,
    shortWithYear: (p) => `${p.weekday} ${p.day} ${p.month} ${p.year}`,
    dayMonth: (p) => `${p.day} ${p.month}`,
    dayMonthYear: (p) => `${p.day} ${p.month} ${p.year}`,
  },
  fr: {
    locale: "fr",
    day: (day) => (day === 1 ? "1er" : String(day)),
    dayOrdinal: (day) => (day === 1 ? "1er" : String(day)),
    long: (p) => `${p.weekday} ${p.day} ${p.month} ${p.year}`,
    short: (p) => `${p.weekday} ${p.day} ${p.month}`,
    shortWithYear: (p) => `${p.weekday} ${p.day} ${p.month} ${p.year}`,
    dayMonth: (p) => `${p.day} ${p.month}`,
    dayMonthYear: (p) => `${p.day} ${p.month} ${p.year}`,
  },
  es: {
    locale: "es",
    day: String,
    dayOrdinal: String,
    long: (p) => `${p.weekday} ${p.day} de ${p.month} de ${p.year}`,
    short: (p) => `${p.weekday} ${p.day} ${p.month}`,
    shortWithYear: (p) => `${p.weekday} ${p.day} ${p.month} ${p.year}`,
    dayMonth: (p) => `${p.day} de ${p.month}`,
    dayMonthYear: (p) => `${p.day} de ${p.month} de ${p.year}`,
  },
};

const namesLong: Intl.DateTimeFormatOptions = { weekday: "long", day: "numeric", month: "long", year: "numeric" };
const namesShort: Intl.DateTimeFormatOptions = { weekday: "short", day: "numeric", month: "short", year: "numeric" };
const weekday: Intl.DateTimeFormatOptions = { weekday: "long" };
const monthsLong: Intl.DateTimeFormatOptions = { day: "numeric", month: "long", year: "numeric" };
const monthsShort: Intl.DateTimeFormatOptions = { day: "numeric", month: "short", year: "numeric" };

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
/** "2 December", with its year ("1 January 2027") when `thisYear` is given and the date is in another year. */
export function formatDayMonth(language: Language, date: Date, thisYear?: number) {
  const parts = dateParts(language, "dayMonth", monthsLong, date);
  return thisYear !== undefined && date.getFullYear() !== thisYear ? dateLayouts[language].dayMonthYear(parts) : dateLayouts[language].dayMonth(parts);
}
/** "Wednesday 2 December", the weekday before the day and month. */
export const formatWeekdayDayMonth = (language: Language, date: Date, thisYear?: number) => `${formatWeekday(language, date)} ${formatDayMonth(language, date, thisYear)}`;
/** "2 Dec": a day and a short month, for a small label. */
export const formatDayMonthShort = (language: Language, date: Date) => {
  const parts = dateParts(language, "dayMonthShort", monthsShort, date);
  return `${parts.day} ${parts.month.replace(/\./g, "")}`;
};
/** "Dec": the month alone, short. */
export const formatMonthShort = (language: Language, date: Date) => dateParts(language, "dayMonthShort", monthsShort, date).month.replace(/\./g, "");
/** "Wed" (no stop after it), for the tile of a date. */
export const formatWeekdayShort = (language: Language, date: Date) => dateParts(language, "short", namesShort, date).weekday.replace(/\./g, "");
/** "Wednesday" */
export const formatWeekday = (language: Language, date: Date) => dateFormat(language, "weekday", weekday).format(date);
/** The seven weekdays, Monday first, as the dates of one week (the first of January 2024 was a Monday). */
const weekOf = (index: number) => new Date(2024, 0, 1 + index);
/** "Wednesday" for the third day of the week (0 is Monday). */
export const formatWeekdayAt = (language: Language, index: number) => formatWeekday(language, weekOf(index));
/** "Wed", cut to two letters ("We"), for a small key: the seven stay different in each language. */
export function formatWeekdayKey(language: Language, index: number) {
  const short = dateFormat(language, "weekdayShort", { weekday: "short" }).format(weekOf(index));
  return Array.from(short.replace(/\./g, "")).slice(0, 2).join("");
}
/** "Monday and Thursday": names joined as the language joins a list. */
export const formatList = (language: Language, items: string[]) => new Intl.ListFormat(language, { style: "long", type: "conjunction" }).format(items);
/** The first letter in capital, for a phrase written to follow other words ("every 2 weeks" alone is "Every 2 weeks"). */
export function upperFirst(language: Language, text: string) {
  const [first = "", ...rest] = Array.from(text);
  return first.toLocaleUpperCase(language) + rest.join("");
}
/** "the 2nd": a day of the month, as the language says it (English "2nd", French "1er" then plain numbers). */
export const formatDayOrdinal = (language: Language, day: number) => dateLayouts[language].dayOrdinal(day);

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

export type TimeFormat = components["schemas"]["TimeFormat"];

/** Formats the typed wall-clock time, with the same patterns as the server's schedule sentence. */
export function formatTime(language: Language, time: string, timeFormat: TimeFormat): string {
  if (timeFormat === "h24") return time;
  const hour24 = Number(time.slice(0, 2));
  const hour = hour24 % 12 || 12;
  const minute = time.slice(3);
  const t = i18n.getFixedT(language);
  return hour24 < 12 ? t("time.am", { hour, minute }) : t("time.pm", { hour, minute });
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
      /** "2 December", with its year when it is not in the year of `today`. */
      dayMonth: (day: string, today?: string) => formatDayMonth(language, parseDay(day), today ? parseDay(today).getFullYear() : undefined),
      /** "Wednesday 2 December", with its year when it is not in the year of `today`. */
      weekdayDayMonth: (day: string, today?: string) => formatWeekdayDayMonth(language, parseDay(day), today ? parseDay(today).getFullYear() : undefined),
      dayMonthShort: (day: string) => formatDayMonthShort(language, parseDay(day)),
      monthShort: (day: string) => formatMonthShort(language, parseDay(day)),
      weekdayShort: (day: string) => formatWeekdayShort(language, parseDay(day)),
      weekdayOfDay: (day: string) => formatWeekday(language, parseDay(day)),
      weekday: (date: Date) => formatWeekday(language, date),
      /** A weekday by its place in the week, Monday first (0 to 6). */
      weekdayAt: (index: number) => formatWeekdayAt(language, index),
      weekdayKey: (index: number) => formatWeekdayKey(language, index),
      list: (items: string[]) => formatList(language, items),
      dayOrdinal: (day: number) => formatDayOrdinal(language, day),
      upperFirst: (text: string) => upperFirst(language, text),
      time: (value: string, timeFormat: TimeFormat) => formatTime(language, value, timeFormat),
      number: (value: number) => formatNumber(language, value),
    }),
    [language],
  );
}
