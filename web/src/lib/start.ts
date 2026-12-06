import type { QueryClient } from "@tanstack/react-query";
import { createQueryClient } from "./query-client";
import { installGlobalErrorReporting } from "./report-error";

/**
 * Start-up wiring for error reporting: installs the global listeners (removed again if the module
 * is hot-reloaded, so they are never installed twice) and returns the app's query client.
 */
export function startErrorReporting(hot?: { dispose(cb: () => void): void }): QueryClient {
  hot?.dispose(installGlobalErrorReporting());
  return createQueryClient();
}
