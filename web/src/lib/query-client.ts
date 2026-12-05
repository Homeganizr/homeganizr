import { MutationCache, QueryCache, QueryClient } from "@tanstack/react-query";
import { reportError } from "./report-error";

/** The app's query client. Failed queries and mutations are reported once, here, for every caller. */
export function createQueryClient(): QueryClient {
  return new QueryClient({
    queryCache: new QueryCache({ onError: (error) => reportError(error, "query error") }),
    mutationCache: new MutationCache({ onError: (error) => reportError(error, "mutation error") }),
  });
}
