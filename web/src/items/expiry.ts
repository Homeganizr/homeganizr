/** Today in the household's time zone, as the server writes a day. */
export function householdToday(timeZone: string, now = new Date()): string {
  // en-CA writes a date as year-month-day.
  return new Intl.DateTimeFormat("en-CA", { timeZone, year: "numeric", month: "2-digit", day: "2-digit" }).format(now);
}
