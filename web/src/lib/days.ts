/**
 * Calendar days as the server writes them ("2026-12-12"), worked out as plain dates: never from the device's clock or
 * time zone. Every function takes and returns such a string.
 */

const toUtc = (day: string) => {
  const [year, month, date] = day.split("-").map(Number);
  return Date.UTC(year!, month! - 1, date!);
};
const fromUtc = (ms: number) => new Date(ms).toISOString().slice(0, 10);
const dayMs = 86_400_000;

/** The day `count` days after `day` (before it when negative). */
export const addDays = (day: string, count: number) => fromUtc(toUtc(day) + count * dayMs);

/** Whole days from `from` to `to`. */
export const daysBetween = (from: string, to: string) => Math.round((toUtc(to) - toUtc(from)) / dayMs);

/** The place of the day in its week, Monday first (0 to 6). */
export const weekdayIndex = (day: string) => (new Date(toUtc(day)).getUTCDay() + 6) % 7;

/** The Monday of the week the day is in. */
export const mondayOf = (day: string) => addDays(day, -weekdayIndex(day));

/** How many weeks (Monday to Sunday) after the week of `today` the week of `day` is. */
export const weeksAfter = (today: string, day: string) => daysBetween(mondayOf(today), mondayOf(day)) / 7;

/** The day of the month, 1 to 31. */
export const dayOfMonth = (day: string) => Number(day.slice(8, 10));

/** The year, as a number. */
export const yearOf = (day: string) => Number(day.slice(0, 4));
