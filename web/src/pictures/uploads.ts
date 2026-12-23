import type { QueryClient } from "@tanstack/react-query";
import { beforeSignOut, isSigningOut, noteNotSaved, sessionKeys } from "../session/queries";

/**
 * The pictures on their way, from the press that started them to the server's answer. Signing out waits for them as it
 * does for counts, and gives them up before the session ends; a session that ends by another road gives them up too. A
 * file this size cannot be sent so that it survives the page, so leaving is asked about while one is on its way.
 */
export type Upload = {
  /** Aborted when the upload is given up: the request that carries it stops, and none is started afterwards. */
  signal: AbortSignal;
  /** The server answered, or nothing more will be sent. Later calls do nothing. */
  end: (saved: boolean) => void;
};

type Flight = { abort: AbortController; done: Promise<boolean>; end: Upload["end"] };

const flying = new WeakMap<QueryClient, Set<Flight>>();
const asking = new WeakMap<QueryClient, (event: BeforeUnloadEvent) => void>();

function ask(event: BeforeUnloadEvent) {
  event.preventDefault();
  // What older browsers look at.
  event.returnValue = true;
}

export function startUpload(queryClient: QueryClient): Upload {
  const abort = new AbortController();
  // The session is being ended: nothing is sent under it any more.
  if (isSigningOut(queryClient)) {
    abort.abort();
    noteNotSaved(queryClient, sessionKeys.pictureNotSaved);
    return { signal: abort.signal, end: () => {} };
  }
  const flights = flying.get(queryClient) ?? new Set<Flight>();
  flying.set(queryClient, flights);
  let resolve: (saved: boolean) => void = () => {};
  const flight: Flight = {
    abort,
    done: new Promise((settle) => (resolve = settle)),
    end(saved) {
      if (!flights.delete(flight)) return;
      resolve(saved);
      const listener = asking.get(queryClient);
      if (flights.size === 0 && listener) window.removeEventListener("beforeunload", listener);
    },
  };
  flights.add(flight);
  const listener = asking.get(queryClient) ?? ((event: BeforeUnloadEvent) => ask(event));
  asking.set(queryClient, listener);
  // The same function is added once, however often this is called.
  window.addEventListener("beforeunload", listener);
  return { signal: abort.signal, end: flight.end };
}

beforeSignOut.add({
  note: sessionKeys.pictureNotSaved,
  send(queryClient) {
    const flights = [...(flying.get(queryClient) ?? [])];
    if (flights.length === 0) return null;
    return Promise.all(flights.map((flight) => flight.done)).then((saved) => saved.every(Boolean));
  },
  // A failure was said where it happened.
  lost: () => false,
  drop(queryClient) {
    const flights = [...(flying.get(queryClient) ?? [])];
    for (const flight of flights) {
      flight.abort.abort();
      flight.end(false);
    }
    return flights.length > 0;
  },
});
