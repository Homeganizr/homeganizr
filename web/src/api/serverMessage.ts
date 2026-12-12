/**
 * Thrown for an answer the server made itself: its message is already in the person's language.
 * `status` is the HTTP status and `code` the contract's stable error code, when the answer had one.
 * A 4xx is a refusal made on purpose for the person, not a bug, and is not reported as an unexpected
 * error (see `isExpectedRefusal`).
 */
export class ServerMessage extends Error {
  readonly status: number;
  readonly code?: string;
  readonly field?: string;

  constructor(message: string, status: number, code?: string, field?: string) {
    super(message);
    this.name = "ServerMessage";
    this.status = status;
    this.code = code;
    this.field = field;
  }
}

/** True for an answer the server gave on purpose to the person (a 4xx), which is not an unexpected error. */
export function isExpectedRefusal(error: unknown): boolean {
  return error instanceof ServerMessage && error.status >= 400 && error.status < 500;
}
