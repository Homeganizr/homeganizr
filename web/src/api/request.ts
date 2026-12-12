import { ServerMessage } from "./serverMessage";

/** The error the server answered with, as a ServerMessage when it has the contract's shape. */
export function serverError(error: unknown, status: number): Error {
  if (typeof error === "object" && error !== null && "message" in error && typeof error.message === "string") {
    const code = "code" in error && typeof error.code === "string" ? error.code : undefined;
    const field = "field" in error && typeof error.field === "string" ? error.field : undefined;
    return new ServerMessage(error.message, status, code, field);
  }
  return Object.assign(new Error(`unexpected answer (${status})`), { status });
}

/** The body of an answer, or the error it carried. */
export function ensureOk<D>(res: { data?: D; error?: unknown; response: Response }): D {
  if (res.error !== undefined) throw serverError(res.error, res.response.status);
  if (res.data === undefined) throw new Error("no answer");
  return res.data;
}
