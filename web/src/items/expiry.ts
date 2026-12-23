import type { TFunction } from "i18next";
import type { useFormat } from "../i18n/format";

/** Today in the household's time zone, as the server writes a day. */
export function householdToday(timeZone: string, now = new Date()): string {
  // en-CA writes a date as year-month-day.
  return new Intl.DateTimeFormat("en-CA", { timeZone, year: "numeric", month: "2-digit", day: "2-digit" }).format(now);
}

/** "Expired 3 May", "Expires today, …" or "Expires …", against the household's day. */
export function expiryText(t: TFunction, format: ReturnType<typeof useFormat>, expiresOn: string, today: string) {
  const date = format.shortDay(expiresOn, today);
  if (expiresOn < today) return t("items.expired", { date });
  return expiresOn === today ? t("items.expiresToday", { date }) : t("items.expires", { date });
}
