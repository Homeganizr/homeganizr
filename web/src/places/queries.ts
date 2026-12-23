import { useCallback, useEffect, useRef, useSyncExternalStore } from "react";
import { queryOptions, useMutation, useQuery, useQueryClient, type QueryClient } from "@tanstack/react-query";
import { sessionEpoch, useSessionEpoch } from "../session/queries";
import { api } from "../api/client";
import { ensureOk, serverError } from "../api/request";
import { ServerMessage } from "../api/serverMessage";
import { memberKey } from "../lib/queryKeys";
import { roomsOf, withOrders, type Place } from "./tree";

export type { Place };
/** A room is a place directly under Home. */
export type Room = Place;

export const placeKeys = {
  /**
   * The household's places: Home, then each place followed by what is inside it. Names are what members typed, not text
   * the server made, so the entry does not depend on the language ("any").
   */
  list: memberKey("any", "places"),
};

/**
 * Each read of the list is numbered when it starts, and the list it returns remembers its number, so that the screen can
 * tell whether what the entry holds was read before or after this device sent an order (see usePlaces). The entry turns
 * off structural sharing for this: a read that returns the same places still stores its own list.
 */
let readsStarted = 0;
const readNumber = new WeakMap<Place[], number>();

export const placesQuery = () =>
  queryOptions({
    queryKey: placeKeys.list,
    queryFn: async ({ signal }): Promise<Place[]> => {
      const number = (readsStarted += 1);
      const places = ensureOk(await api.GET("/api/v1/places", { signal }));
      readNumber.set(places, number);
      return places;
    },
    structuralSharing: false,
    // The live connection keeps it current, and a reconnect refetches it.
    staleTime: 60_000,
  });

/** The server's list with this device's orders laid over it, narrowed by `pick`. */
function usePlaceList(pick: (places: Place[]) => Place[]) {
  const queryClient = useQueryClient();
  useSessionEpoch(); // the order of a session that ended is not shown to the next
  const overlay = useSyncExternalStore(
    (listener) => subscribe(queryClient, listener),
    () => overlayOf(queryClient),
  );
  const select = useCallback(
    (places: Place[]) => {
      const orders = new Map<string, string[]>();
      for (const [parent, saved] of overlay.saved) {
        if ((readNumber.get(places) ?? 0) <= saved.after) orders.set(parent, saved.ids);
      }
      for (const [parent, ids] of overlay.pending) orders.set(parent, ids);
      return pick(withOrders(places, orders));
    },
    [overlay, pick],
  );
  return useQuery({ ...placesQuery(), select });
}

const everything = (places: Place[]) => places;

/**
 * The household's places: the server's list, as GET /places returned it, with this device's order laid over it while
 * that order is newer than the list (the entry itself is never written: see Overlay).
 */
export const usePlaces = () => usePlaceList(everything);

/** The household's rooms, in the household's order. */
export const useRooms = () => usePlaceList(roomsOf);

/** Why a request about a place was refused, in the contract's terms; "failed" is anything else. */
export type PlaceRefusal = (typeof refusals)[number] | "failed";

const refusals = [
  "invalid_name",
  "place_name_taken",
  "place_too_deep",
  "too_many_places",
  "place_not_found",
  "parent_not_found",
  "places_changed",
  "home_is_fixed",
  "place_inside_itself",
  "moved_up_name_taken",
] as const;

export function refusalOf(error: unknown): PlaceRefusal {
  const code = error instanceof ServerMessage ? error.code : undefined;
  return refusals.find((refusal) => refusal === code) ?? "failed";
}

/**
 * The server's list is the truth, and the browser never writes it into the entry: after a live signal, and after every
 * request about places settles (whatever its outcome), the entry is invalidated and read again, by a read that starts
 * now. TanStack Query (5.x) replaces a read on its way only when the entry already holds data; with none yet (the first
 * read) it would let the old read stand in for the new one, and that read can predate the signal. So a read on its way
 * is cancelled here first, the way the library cancels it when there is data, and the one that follows starts after.
 * The read is asked for even when no screen shows the list, since an older read landing would otherwise mark the entry
 * fresh.
 */
function invalidatePlaces(queryClient: QueryClient) {
  const query = queryClient.getQueryCache().find({ queryKey: placeKeys.list, exact: true });
  if (query && query.state.fetchStatus !== "idle") {
    void query.cancel({ silent: true });
    return queryClient.invalidateQueries({ queryKey: placeKeys.list, exact: true, refetchType: "all" });
  }
  return queryClient.invalidateQueries({ queryKey: placeKeys.list, exact: true });
}

/** Reads the places again, after a write that the list shows. */
export const refreshPlaces = invalidatePlaces;

/** The live message `places.changed` carries no list: it only says that the entry is out of date. */
export function applyPlacesChanged(queryClient: QueryClient) {
  void invalidatePlaces(queryClient);
}

/**
 * What this device's reorders lay over the server's list, by parent. Replaced, never changed in place, so that it can
 * be a snapshot for useSyncExternalStore.
 */
type Overlay = {
  /** The latest order asked for while a request is on its way or waiting: shown whatever the list says. */
  pending: ReadonlyMap<string, string[]>;
  /**
   * The last order the server confirmed, and `after`, how many reads had started when the request carrying it was
   * sent. It is shown only over a list read no later than that: a read started after the request went out is the
   * server's word on what came next (another device may have moved the places since), so the list wins from then on. A
   * failed read never takes it away, so a failure never shows an order older than one the server gave.
   */
  saved: ReadonlyMap<string, { ids: string[]; after: number }>;
};
const noOverlay: Overlay = { pending: new Map(), saved: new Map() };

/**
 * The reorders of this device, one queue per query client and session (not per screen): leaving Things and coming back
 * finds the same queue, and a new session starts with an empty one.
 */
type Failure = "places_changed" | "failed";
type Reorders = {
  epoch: number;
  running: boolean;
  /** The latest order wanted for each parent, not sent yet. */
  wanted: Map<string, string[]>;
  /** Waits for the quiet period after the latest move before the wanted orders are sent. */
  timer: ReturnType<typeof setTimeout> | null;
  overlay: Overlay;
  failed: Set<(reason: Failure) => void>;
};
const reorders = new WeakMap<QueryClient, Reorders>();
const listeners = new WeakMap<QueryClient, Set<() => void>>();

function subscribe(queryClient: QueryClient, listener: () => void) {
  const set = listeners.get(queryClient) ?? new Set();
  listeners.set(queryClient, set);
  set.add(listener);
  return () => void set.delete(listener);
}
function show(queryClient: QueryClient, state: Reorders, overlay: Overlay) {
  state.overlay = overlay;
  listeners.get(queryClient)?.forEach((listener) => listener());
}

function reordersOf(queryClient: QueryClient): Reorders {
  const epoch = sessionEpoch(queryClient);
  let state = reorders.get(queryClient);
  if (!state || state.epoch !== epoch) {
    // A drain of the session before sees its epoch has gone and does nothing more.
    state = { epoch, running: false, wanted: new Map(), timer: null, overlay: noOverlay, failed: new Set() };
    reorders.set(queryClient, state);
    show(queryClient, state, noOverlay);
  }
  return state;
}

function overlayOf(queryClient: QueryClient): Overlay {
  const state = reorders.get(queryClient);
  return state && state.epoch === sessionEpoch(queryClient) ? state.overlay : noOverlay;
}

/** Sends the wanted orders one at a time, the latest only, until nothing is wanted; then reads the list again. */
async function drain(queryClient: QueryClient, state: Reorders) {
  const alive = () => sessionEpoch(queryClient) === state.epoch && reorders.get(queryClient) === state;
  state.running = true;
  const saved = new Map(state.overlay.saved);
  let failure: Failure | null = null;
  try {
    while (state.wanted.size > 0 && !state.timer && alive()) {
      const [parent, ids] = [...state.wanted][0]!;
      state.wanted.delete(parent);
      const after = readsStarted;
      const places = ensureOk(
        await api.PUT("/api/v1/places/{placeId}/order", {
          params: { path: { placeId: parent } },
          body: { place_ids: ids },
        }),
      );
      saved.set(parent, { ids: places.map((place) => place.id), after });
    }
  } catch (error) {
    failure = refusalOf(error) === "places_changed" ? "places_changed" : "failed";
  }
  if (!alive()) return; // the session this belonged to is over: nothing of it reaches the next
  state.running = false;
  if (failure) {
    state.wanted.clear();
    clearTimeout(state.timer ?? undefined);
    state.timer = null;
  }
  // An order that came in during the quiet period is still waiting, and still shown.
  show(queryClient, state, { pending: new Map(state.wanted), saved });
  void invalidatePlaces(queryClient);
  if (failure) state.failed.forEach((tell) => tell(failure));
}

/** How long the member must stop moving places before the order is sent (the server limits these writes). */
export const reorderQuietMs = 300;

/** Sends the wanted order now, without waiting for the quiet period; a request on its way takes it when it ends. */
function flush(queryClient: QueryClient, state: Reorders) {
  clearTimeout(state.timer ?? undefined);
  state.timer = null;
  if (state.epoch !== sessionEpoch(queryClient) || reorders.get(queryClient) !== state) return;
  if (state.wanted.size > 0 && !state.running) void drain(queryClient, state);
}

/**
 * Orders the places inside one place. The new order is shown at once, but only as an overlay on the server's list (see
 * usePlaces), and sent once the member has paused for a short while (reorderQuietMs), so that a held key is one request
 * and not a flood. A press that comes while a request is on its way is folded into one next request with the latest
 * order, so the server never sees two orders race; a waiting order is sent at once when the screen is left or the page
 * is hidden; the queue belongs to the session, not to the screen. A request that fails, whatever the reason, takes its
 * order away (the list is the server's last known one, and is read again) and `onFailed` is told why.
 */
export function useReorderPlaces(onFailed: (reason: Failure) => void) {
  const queryClient = useQueryClient();
  const callback = useRef(onFailed);
  useEffect(() => {
    callback.current = onFailed;
  });
  useEffect(() => {
    const tell = (reason: Failure) => callback.current(reason);
    const state = reordersOf(queryClient);
    state.failed.add(tell);
    const leaving = () => {
      if (document.visibilityState === "hidden") flush(queryClient, state);
    };
    const gone = () => flush(queryClient, state);
    document.addEventListener("visibilitychange", leaving);
    window.addEventListener("pagehide", gone);
    return () => {
      document.removeEventListener("visibilitychange", leaving);
      window.removeEventListener("pagehide", gone);
      state.failed.delete(tell);
      gone(); // leaving the screen must not lose an order that is waiting
    };
  }, [queryClient]);

  return (parent: string, ids: string[]) => {
    const state = reordersOf(queryClient);
    state.wanted.set(parent, ids);
    show(queryClient, state, { ...state.overlay, pending: new Map([...state.overlay.pending, [parent, ids]]) });
    clearTimeout(state.timer ?? undefined);
    state.timer = setTimeout(() => flush(queryClient, state), reorderQuietMs);
  };
}

/**
 * The list is read again after a write settles, but the write is over when the server has answered it: the callback
 * returns nothing, so the mutation (and the controls busy with it) does not wait for the read.
 */
const reconcile = (queryClient: QueryClient) => () => {
  void invalidatePlaces(queryClient);
};

/**
 * The writes about places use networkMode "always": offline, the request is attempted and fails at once into the
 * screen's note, rather than waiting in the library's paused queue with the controls busy and firing later on its own.
 * Each throws a ServerMessage with the contract's code when the server refuses.
 */
function usePlaceWrite<T, R>(write: (variables: T) => Promise<R>) {
  const queryClient = useQueryClient();
  return useMutation({ mutationFn: write, onSettled: reconcile(queryClient), networkMode: "always" }).mutateAsync;
}

export const useAddPlace = () =>
  usePlaceWrite(async (body: { parent_id: string; name: string }) =>
    ensureOk(await api.POST("/api/v1/places", { body })),
  );

export const useRenamePlace = () =>
  usePlaceWrite(async ({ placeId, name }: { placeId: string; name: string }) =>
    ensureOk(await api.PATCH("/api/v1/places/{placeId}", { params: { path: { placeId } }, body: { name } })),
  );

export const useMovePlace = () =>
  usePlaceWrite(async ({ placeId, parent }: { placeId: string; parent: string }) =>
    ensureOk(
      await api.PUT("/api/v1/places/{placeId}/parent", {
        params: { path: { placeId } },
        body: { parent_id: parent },
      }),
    ),
  );

export const useDeletePlace = () =>
  usePlaceWrite(async (placeId: string) => {
    const res = await api.DELETE("/api/v1/places/{placeId}", { params: { path: { placeId } } });
    if (res.error !== undefined) throw serverError(res.error, res.response.status);
  });
