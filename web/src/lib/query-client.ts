import { MutationCache, QueryCache, QueryClient, type QueryClientConfig } from "@tanstack/react-query";
import { reportError } from "./report-error";

/** The app's query client. Failed queries and mutations are reported once, here, for every caller. */
export function createQueryClient(config: QueryClientConfig = {}): QueryClient {
  return new QueryClient({
    ...config,
    queryCache: new QueryCache({ onError: (error) => reportError(error, "query error") }),
    mutationCache: new MutationCache({ onError: (error) => reportError(error, "mutation error") }),
  });
}
