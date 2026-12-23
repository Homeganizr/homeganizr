import type { TFunction } from "i18next";
import { ServerMessage } from "../api/serverMessage";

/** The refusals whose words, the server's, say what is wrong with the file or why it cannot be taken now. */
const spoken = new Set([
  "unsupported_media_type",
  "unsupported_picture",
  "unreadable_picture",
  "picture_too_many_pixels",
  "payload_too_large",
  "too_many_pictures",
  "too_many_requests",
  "upload_interrupted",
  "unavailable",
]);

/**
 * A 413 without the app's own code comes from something in front of the server, such as a proxy with a lower limit.
 * Trying again can never work. (A proxy that resets the connection instead cannot be told from any network error.)
 */
function tooLargeOnTheWay(error: unknown) {
  if (typeof error !== "object" || error === null || !("status" in error) || error.status !== 413) return false;
  return !(error instanceof ServerMessage && spoken.has(error.code ?? ""));
}

/**
 * What to say when a picture was not saved. A refusal during a large upload can reach the browser as a network error,
 * so anything else gets a plain general line.
 */
export function sendNote(t: TFunction, error: unknown): string {
  if (error instanceof ServerMessage && error.code && spoken.has(error.code)) return error.message;
  if (tooLargeOnTheWay(error)) return t("picture.notAccepted");
  return t("picture.failed");
}

/**
 * The line under "The picture of … was not saved". The general line and a busy server's words say that again, so there
 * only what to do is said.
 */
export function unsentReason(t: TFunction, error: unknown): string {
  if (error instanceof ServerMessage && error.code !== "unavailable" && spoken.has(error.code ?? ""))
    return error.message;
  if (tooLargeOnTheWay(error)) return t("picture.notAccepted");
  return t("picture.retry");
}
