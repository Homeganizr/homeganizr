import { useCallback, useEffect, useSyncExternalStore } from "react";
import { useQueryClient, type QueryClient } from "@tanstack/react-query";
import { api } from "../api/client";
import { ensureOk } from "../api/request";
import { ServerMessage } from "../api/serverMessage";
import { beforeSignOut, sessionEpoch, signOutStage, useSessionEpoch } from "../session/queries";
import { invalidateItems, readNumberOf, readsSoFar } from "./queries";

/**
 * Counting by hand. The presses of a run, or of a held key, are added up and sent as one change, a short while after the
 * last one. The count is shown at once, laid over what the server last said:
 *
 * - while a change is on its way, over the quantity it was sent from, because a read landing now may or may not hold it
 *   already and would count it twice;
 * - once answered, the answer wins over every read that started before it;
 * - otherwise over the latest read, so that the counts of others show between two presses.
 *
 * The queue belongs to the session, not to a screen: a run is sent when the member leaves, and its answer is still
 * heard. When the window is hidden or closed, what is pending is sent at once, beside a request on its way. A refused
 * or failed change drops what was pending, never sends it again, and says so. Signing out waits a little for the
 * answers, and says on the sign-in screen when one did not confirm (see `beforeSignOut`).
 *
 * A browser gives one server only six connections (HTTP/1.1), shared by all its tabs, and counts that are never
 * answered must not keep a sign-out from leaving. So a count is an ordinary request that can be aborted, which frees
 * its connection; just before the sign-out is sent, every tab aborts its counts and sends none. Only what is still
 * unsent when the page goes away is sent `keepalive`, and never while a sign-out is under way.
 */
export const countQuietMs = 700;
export const quantityLimit = 9999;
/** A change not answered by then is given up: the presses that wait behind it must not wait for ever. */
export const countTimeoutMs = 15_000;

export type CountProblem = { itemId: string; name: string; reason: "range" | "none" | "gone" | "failed" };

type Entry = {
  name: string;
  /** Added up, not sent yet. */
  pending: number;
  /** On its way: the sum of the changes, and how many requests carry them. */
  inflight: number;
  out: number;
  /** How many requests were refused or got no answer. */
  failures: number;
  /** The quantity the changes are laid over: kept up to date by each draw while nothing is on its way. */
  base: number;
  /** The last answer, and how many reads had started when it came. */
  saved?: { quantity: number; after: number };
  timer?: ReturnType<typeof setTimeout>;
  held: boolean;
  /** The member left the screen: what is pending goes as soon as the request on its way is answered. */
  urgent: boolean;
};

type Snapshot = { version: number; problem: CountProblem | null };
/** `unseen`: the problem has not been on screen yet. */
type Counting = {
  epoch: number;
  items: Map<string, Entry>;
  snapshot: Snapshot;
  unseen: boolean;
  /** The requests on their way, so that a sign-out can abort them. */
  flights: Set<AbortController>;
};

const stores = new WeakMap<QueryClient, Counting>();
const listeners = new WeakMap<QueryClient, Set<() => void>>();
const nothing: Snapshot = { version: 0, problem: null };

function storeOf(queryClient: QueryClient): Counting {
  const epoch = sessionEpoch(queryClient);
  let store = stores.get(queryClient);
  if (!store || store.epoch !== epoch) {
    store?.items.forEach((entry) => clearTimeout(entry.timer));
    store = { epoch, items: new Map(), snapshot: nothing, unseen: false, flights: new Set() };
    stores.set(queryClient, store);
  }
  return store;
}

const alive = (queryClient: QueryClient, store: Counting) =>
  stores.get(queryClient) === store && store.epoch === sessionEpoch(queryClient);

const wake = (queryClient: QueryClient) => listeners.get(queryClient)?.forEach((listener) => listener());

function changed(queryClient: QueryClient, store: Counting, problem = store.snapshot.problem) {
  store.snapshot = { version: store.snapshot.version + 1, problem };
  wake(queryClient);
}

const clamp = (value: number) => Math.min(quantityLimit, Math.max(0, value));

/** What to show for an item whose latest read, numbered `read`, said `quantity`. */
function shownOf(store: Counting, itemId: string, quantity: number | undefined, read: number): number | undefined {
  const entry = store.items.get(itemId);
  if (!entry || quantity === undefined) return quantity;
  if (entry.out === 0) entry.base = entry.saved && read <= entry.saved.after ? entry.saved.quantity : quantity;
  return clamp(entry.base + entry.inflight + entry.pending);
}

function arm(queryClient: QueryClient, store: Counting, itemId: string, entry: Entry) {
  clearTimeout(entry.timer);
  entry.timer = entry.held
    ? undefined
    : setTimeout(() => {
        entry.timer = undefined;
        send(queryClient, store, itemId);
      }, countQuietMs);
}

/** One change. Not answered in `countTimeoutMs`, or in the way of a sign-out, it is aborted: it may have been saved. */
async function post(queryClient: QueryClient, store: Counting, itemId: string, delta: number, keepalive: boolean) {
  if (signOutStage(queryClient) === "sent") throw new Error("a sign-out is on its way");
  const limit = new AbortController();
  const timer = setTimeout(() => limit.abort(), countTimeoutMs);
  store.flights.add(limit);
  try {
    return ensureOk(
      await api.POST("/api/v1/items/{itemId}/quantity-changes", {
        params: { path: { itemId } },
        body: { delta },
        keepalive,
        signal: limit.signal,
      }),
    );
  } finally {
    clearTimeout(timer);
    store.flights.delete(limit);
  }
}

function reasonOf(error: unknown): CountProblem["reason"] {
  const code = error instanceof ServerMessage ? error.code : undefined;
  if (code === "quantity_out_of_range") return "range";
  if (code === "no_quantity") return "none";
  return code === "item_not_found" ? "gone" : "failed";
}

/** One request per item at a time, except when the window is hidden or closed (see `flushForGood`). */
function send(queryClient: QueryClient, store: Counting, itemId: string) {
  const entry = store.items.get(itemId);
  if (!entry || !alive(queryClient, store) || entry.out !== 0 || entry.pending === 0) return;
  dispatch(queryClient, store, itemId, entry);
}

function dispatch(queryClient: QueryClient, store: Counting, itemId: string, entry: Entry, keepalive = false) {
  clearTimeout(entry.timer);
  entry.timer = undefined;
  const delta = entry.pending;
  entry.inflight += delta;
  entry.out += 1;
  entry.pending = 0;
  void (async () => {
    // Only a failure of this request says something: a note raised meanwhile by another item stays.
    let problem: CountProblem | undefined;
    try {
      const item = await post(queryClient, store, itemId, delta, keepalive);
      if (!alive(queryClient, store)) return wake(queryClient);
      entry.inflight -= delta;
      entry.out -= 1;
      // With another request still on its way the answer may or may not hold it: only this change is taken in.
      if (entry.out !== 0) entry.base = clamp(entry.base + delta);
      else if (item.quantity !== undefined) {
        entry.saved = { quantity: item.quantity, after: readsSoFar() };
        entry.base = item.quantity;
      }
    } catch (error) {
      if (!alive(queryClient, store)) return wake(queryClient);
      entry.inflight -= delta;
      entry.out -= 1;
      entry.failures += 1;
      store.unseen = true;
      // What was pressed since was counted from a number that is wrong: it goes too.
      entry.pending = 0;
      clearTimeout(entry.timer);
      entry.timer = undefined;
      problem = { itemId, name: entry.name, reason: reasonOf(error) };
    }
    if (![...store.items.values()].some((other) => other.pending !== 0 || other.out !== 0)) unwatchWindow(queryClient);
    changed(queryClient, store, problem);
    void invalidateItems(queryClient);
    if (entry.pending !== 0 && (entry.urgent || (!entry.timer && !entry.held))) send(queryClient, store, itemId);
  })();
}

/** The member left the screen: every pending run is sent now, or right after the one on its way. */
function flush(queryClient: QueryClient) {
  const store = storeOf(queryClient);
  for (const [itemId, entry] of store.items) {
    entry.held = false;
    entry.urgent = true;
    send(queryClient, store, itemId);
  }
}

/**
 * The window is hidden or closing: there may be no later, so what is pending is sent beside the request on its way.
 * The window may come back, so the answer is heard as any other.
 */
function flushForGood(queryClient: QueryClient, keepalive = false) {
  const store = storeOf(queryClient);
  for (const [itemId, entry] of store.items)
    if (entry.pending !== 0) dispatch(queryClient, store, itemId, entry, keepalive);
}

/**
 * The window is listened to while a count is pending or unanswered, whichever screen is open by then: a run can still be
 * waiting behind a request after the member has left the screen that counted it.
 */
const watchers = new WeakMap<QueryClient, { hidden: () => void; gone: () => void }>();

function watchWindow(queryClient: QueryClient) {
  const watcher = watchers.get(queryClient) ?? {
    hidden: () => {
      if (document.visibilityState === "hidden") flushForGood(queryClient);
    },
    // Going away: what is sent now has to outlive the page, unless a sign-out needs the connections.
    gone: () => flushForGood(queryClient, signOutStage(queryClient) === null),
  };
  watchers.set(queryClient, watcher);
  // The same function is added once, however often this is called.
  document.addEventListener("visibilitychange", watcher.hidden);
  window.addEventListener("pagehide", watcher.gone);
}

function unwatchWindow(queryClient: QueryClient) {
  const watcher = watchers.get(queryClient);
  if (!watcher) return;
  document.removeEventListener("visibilitychange", watcher.hidden);
  window.removeEventListener("pagehide", watcher.gone);
}

/**
 * Sends what is pending for an item and resolves once nothing of it is on its way, so that a quantity typed afterwards
 * is not counted on top of: true unless a change was refused or got no answer meanwhile. Null when there is nothing to
 * wait for.
 */
function settle(queryClient: QueryClient, itemId: string): Promise<boolean> | null {
  const store = storeOf(queryClient);
  const entry = store.items.get(itemId);
  const idle = () => !entry || (entry.pending === 0 && entry.out === 0);
  if (!entry || idle()) return null;
  const failures = entry.failures;
  return new Promise((resolve) => {
    const set = listeners.get(queryClient) ?? new Set<() => void>();
    listeners.set(queryClient, set);
    const check = () => {
      if (alive(queryClient, store) && !idle()) return;
      set.delete(check);
      resolve(entry.failures === failures);
    };
    set.add(check);
    entry.held = false;
    entry.urgent = true;
    send(queryClient, store, itemId);
  });
}

// Signing out ends the session the pending presses belong to: all of them are sent at once, beside a request on its way,
// and their answers awaited for as long as sign-out waits. A change that failed earlier, with its note never on screen,
// counts as not saved too.
beforeSignOut.add({
  send(queryClient) {
    flushForGood(queryClient);
    const waits = [...storeOf(queryClient).items.keys()].flatMap((itemId) => settle(queryClient, itemId) ?? []);
    return waits.length > 0 ? Promise.all(waits).then((saved) => saved.every(Boolean)) : null;
  },
  abort(queryClient) {
    const store = storeOf(queryClient);
    const unanswered = [...store.items.values()].some((entry) => entry.pending !== 0 || entry.out !== 0);
    store.flights.forEach((flight) => flight.abort());
    // What was not sent yet fails in the same way, without a request (see `post`).
    flushForGood(queryClient);
    return unanswered;
  },
  lost(queryClient) {
    const store = storeOf(queryClient);
    return store.unseen && store.snapshot.problem !== null;
  },
});

/** For a screen that shows quantities and keys to change them. Leaving it sends what is pending. */
export function useCounting() {
  const queryClient = useQueryClient();
  useSessionEpoch();
  const subscribe = useCallback(
    (listener: () => void) => {
      const set = listeners.get(queryClient) ?? new Set();
      listeners.set(queryClient, set);
      set.add(listener);
      return () => void set.delete(listener);
    },
    [queryClient],
  );
  const snapshot = useSyncExternalStore(subscribe, () => storeOf(queryClient).snapshot);

  useEffect(() => () => flush(queryClient), [queryClient]);

  return {
    problem: snapshot.problem,
    /** The quantity to show for an item as `data`, a list or an item read from the server, holds it. */
    shown: (item: { id: string; quantity?: number }, data: object | undefined) =>
      shownOf(storeOf(queryClient), item.id, item.quantity, readNumberOf(data)),
    /** Counts one press. Returns the new quantity, or undefined when the press is past 0 or 9999. */
    press(item: { id: string; name: string; quantity?: number }, data: object | undefined, delta: 1 | -1) {
      const store = storeOf(queryClient);
      const current = shownOf(store, item.id, item.quantity, readNumberOf(data));
      if (current === undefined) return undefined;
      const next = current + delta;
      if (next < 0 || next > quantityLimit) return undefined;
      let entry = store.items.get(item.id);
      if (!entry) {
        entry = {
          name: item.name,
          pending: 0,
          inflight: 0,
          out: 0,
          failures: 0,
          base: current,
          held: false,
          urgent: false,
        };
        store.items.set(item.id, entry);
      }
      entry.name = item.name;
      entry.urgent = false;
      entry.pending += delta;
      watchWindow(queryClient);
      arm(queryClient, store, item.id, entry);
      changed(queryClient, store, null);
      return next;
    },
    /** A key held down repeats its press: the run ends when it is released. */
    hold(itemId: string, held: boolean) {
      const store = storeOf(queryClient);
      const entry = store.items.get(itemId);
      if (!entry || entry.held === held) return;
      entry.held = held;
      arm(queryClient, store, itemId, entry);
    },
    settle: (itemId: string) => settle(queryClient, itemId),
    /** The problem is on screen. */
    sawProblem() {
      storeOf(queryClient).unseen = false;
    },
    dismissProblem() {
      const store = storeOf(queryClient);
      if (store.snapshot.problem) changed(queryClient, store, null);
    },
  };
}
