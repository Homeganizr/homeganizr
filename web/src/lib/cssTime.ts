/**
 * The longest time a token may name: one minute. The longest real one is the 6 seconds of the Undo window, so a minute
 * is far above any use, and far below the 2^31 - 1 milliseconds (about 25 days) past which `setTimeout` runs at once. A
 * time above it is a mistake, and is read as unreadable, so that the caller's fallback applies.
 */
export const maxCssTimeMs = 60_000;

const TIME = /^([+-]?(?:\d+\.?\d*|\.\d+)(?:e[+-]?\d+)?)(ms|s)?$/i;

/**
 * A CSS time, as a custom property hands it to JavaScript, in milliseconds; `null` when it is not a time or is above `maxCssTimeMs`.
 *
 * The text is the one the stylesheet was built into, not the one written in the source: a minifier turns `6000ms` into
 * `6s` and `260ms` into `.26s`. So the unit is read, never assumed. A bare number is taken as milliseconds.
 */
export function cssTimeMs(text: string): number | null {
  const match = TIME.exec(text.trim());
  if (!match) return null;
  const amount = Number(match[1]);
  if (!Number.isFinite(amount)) return null;
  const ms = match[2]?.toLowerCase() === "s" ? amount * 1000 : amount;
  return ms <= maxCssTimeMs ? ms : null;
}

/** The time in milliseconds of a CSS custom property of the page (`--motion-undo`), or `fallback` if it is missing, not a time, or not above zero. */
export function motionMs(property: string, fallback: number): number {
  const ms = cssTimeMs(getComputedStyle(document.documentElement).getPropertyValue(property));
  return ms !== null && ms > 0 ? ms : fallback;
}
