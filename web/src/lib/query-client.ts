import { MutationCache, QueryCache, QueryClient, type QueryClientConfig } from "@tanstack/react-query";
import { isExpectedRefusal } from "../api/serverMessage";
import { reportError } from "./report-error";

/** A request the app itself stopped, on purpose. */
export class GivenUp extends Error {
  override name = "GivenUp";
}

/** An answer the server made on purpose for the person (a 4xx), or a request given up, is not an unexpected error. */
function report(error: unknown, context: string) {
  if (!isExpectedRefusal(error) && !(error instanceof GivenUp)) reportError(error, context);
}

/** The app's query client. Failed queries and mutations are reported once, here, for every caller. */
export function createQueryClient(config: QueryClientConfig = {}): QueryClient {
  return new QueryClient({
    ...config,
    queryCache: new QueryCache({ onError: (error) => report(error, "query error") }),
    mutationCache: new MutationCache({ onError: (error) => report(error, "mutation error") }),
  });
}
