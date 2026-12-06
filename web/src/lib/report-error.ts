/**
 * The single place unexpected frontend errors go. In development they are written to the browser
 * console; in production nothing happens yet. A later change that ships errors to the server would
 * do it here and nowhere else.
 *
 * Pass the error object and a static context label only: never request payloads, form values or
 * anything a member wrote, and never tokens.
 */
export function reportError(error: unknown, context: string): void {
  if (!import.meta.env.DEV) return;
  console.error(`[${context}]`, error);
}

/** Reports errors nothing else caught. Call once at start-up; the returned function removes the listeners. */
export function installGlobalErrorReporting(): () => void {
  const onError = (event: ErrorEvent) => reportError(event.error ?? event.message, "window error");
  const onRejection = (event: PromiseRejectionEvent) => reportError(event.reason, "unhandled rejection");
  window.addEventListener("error", onError);
  window.addEventListener("unhandledrejection", onRejection);
  return () => {
    window.removeEventListener("error", onError);
    window.removeEventListener("unhandledrejection", onRejection);
  };
}
