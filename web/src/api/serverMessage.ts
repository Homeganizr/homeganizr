/**
 * Thrown for an answer the server made itself: its message is already in the person's language.
 * `status` is the HTTP status. A 4xx is a refusal made on purpose for the person, not a bug, and is
 * not reported as an unexpected error (see `isExpectedRefusal`).
 */
export class ServerMessage extends Error {
  readonly status: number;

  constructor(message: string, status: number) {
    super(message);
    this.name = "ServerMessage";
    this.status = status;
  }
}

/** True for an answer the server gave on purpose to the person (a 4xx), which is not an unexpected error. */
export function isExpectedRefusal(error: unknown): boolean {
  return error instanceof ServerMessage && error.status >= 400 && error.status < 500;
}
