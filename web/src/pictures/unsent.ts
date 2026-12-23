import { useSyncExternalStore } from "react";
import { useQueryClient, type QueryClient } from "@tanstack/react-query";
import { sessionEpoch, useSessionEpoch } from "../session/queries";

/** A picture change that failed after the member had left the screen it was made on. */
export type Unsent = { what: "send" | "remove"; name: string; error: unknown };

type Held = { epoch: number; unsent: Unsent };
const held = new WeakMap<QueryClient, Held>();
const listeners = new WeakMap<QueryClient, Set<() => void>>();

function put(queryClient: QueryClient, next: Held | null) {
  if (next) held.set(queryClient, next);
  else held.delete(queryClient);
  listeners.get(queryClient)?.forEach((listener) => listener());
}

/**
 * Taken when a change starts, told if it fails with nobody left to say it to. It belongs to the session it started in:
 * the next member to sign in on this device is told nothing of it.
 */
export function unsentReporter(queryClient: QueryClient) {
  const epoch = sessionEpoch(queryClient);
  return (unsent: Unsent) => {
    if (sessionEpoch(queryClient) === epoch) put(queryClient, { epoch, unsent });
  };
}

export function useUnsent() {
  const queryClient = useQueryClient();
  const epoch = useSessionEpoch();
  const found = useSyncExternalStore(
    (listener) => {
      const set = listeners.get(queryClient) ?? new Set();
      listeners.set(queryClient, set);
      set.add(listener);
      return () => void set.delete(listener);
    },
    () => held.get(queryClient),
  );
  return { unsent: found?.epoch === epoch ? found.unsent : null, dismiss: () => put(queryClient, null) };
}
