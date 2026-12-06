import { useCallback, useEffect, useRef, useSyncExternalStore } from "react";
import { queryOptions, useMutation, useQuery, useQueryClient, type QueryClient } from "@tanstack/react-query";
import { sessionEpoch, useSessionEpoch } from "../session/queries";
import { api } from "../api/client";
import { ensureOk, serverError } from "../api/request";
import { ServerMessage } from "../api/serverMessage";
import type { components } from "../api/gen/schema";
import { memberKey } from "../lib/queryKeys";

export type Room = components["schemas"]["Room"];

export const roomKeys = {
  /**
   * The household's rooms, in the household's order. Room names are what members typed, not text the server made, so
   * the entry does not depend on the language ("any").
   */
  list: memberKey("any", "rooms"),
};

export const roomsQuery = () =>
  queryOptions({
    queryKey: roomKeys.list,
    queryFn: async ({ signal }): Promise<Room[]> => ensureOk(await api.GET("/api/v1/rooms", { signal })),
    // The live connection keeps it current, and a reconnect refetches it.
    staleTime: 60_000,
  });

/**
 * The household's rooms: the server's list, as GET /rooms returned it. While a reorder of this device is on its way,
 * its order is what is shown (the entry itself is never written with an order the server has not confirmed).
 */
export function useRooms() {
  const queryClient = useQueryClient();
  useSessionEpoch(); // the order of a session that ended is not shown to the next
  const pending = useSyncExternalStore(
    (listener) => subscribe(queryClient, listener),
    () => pendingOrder(queryClient),
  );
  const select = useCallback((rooms: Room[]) => (pending ? inOrder(rooms, pending) : rooms), [pending]);
  return useQuery({ ...roomsQuery(), select });
}

/** Why a request about a room was refused, in the contract's terms; "failed" is anything else. */
export type RoomRefusal = "invalid_name" | "room_name_taken" | "too_many_rooms" | "room_not_found" | "rooms_changed" | "failed";

const refusals: readonly string[] = ["invalid_name", "room_name_taken", "too_many_rooms", "room_not_found", "rooms_changed"];

export function refusalOf(error: unknown): RoomRefusal {
  if (error instanceof ServerMessage && error.code && refusals.includes(error.code)) return error.code as RoomRefusal;
  return "failed";
}

/** The rooms in the order of `ids`; a room missing from `ids` goes last, an id with no room is dropped. */
function inOrder(rooms: Room[], ids: string[]): Room[] {
  const byId = new Map(rooms.map((room) => [room.id, room]));
  const ordered = ids.flatMap((id) => byId.get(id) ?? []);
  const placed = new Set(ids);
  return [...ordered, ...rooms.filter((room) => !placed.has(room.id))];
}

/**
 * The server's list is the truth, and the browser never writes it into the entry: after a live signal, and after every
 * request about rooms settles (whatever its outcome), the entry is invalidated and read again. Invalidating cancels a
 * read that started earlier, so the one that lands is the latest asked.
 */
const invalidateRooms = (queryClient: QueryClient) => queryClient.invalidateQueries({ queryKey: roomKeys.list });

/** The live message `rooms.changed` carries no list: it only says that the entry is out of date. */
export function applyRoomsChanged(queryClient: QueryClient) {
  void invalidateRooms(queryClient);
}

/**
 * The reorders of this device, one queue per query client and session (not per screen): leaving House and coming back
 * finds the same queue, and a new session starts with an empty one.
 */
type Reorders = {
  epoch: number;
  running: boolean;
  /** The latest order wanted, not sent yet. */
  wanted: string[] | null;
  /** The order shown while a reorder is on its way; null when none is. */
  shown: string[] | null;
  failed: Set<(reason: "rooms_changed" | "failed") => void>;
};
const reorders = new WeakMap<QueryClient, Reorders>();
const listeners = new WeakMap<QueryClient, Set<() => void>>();

function subscribe(queryClient: QueryClient, listener: () => void) {
  const set = listeners.get(queryClient) ?? new Set();
  listeners.set(queryClient, set);
  set.add(listener);
  return () => void set.delete(listener);
}
const changed = (queryClient: QueryClient) => listeners.get(queryClient)?.forEach((listener) => listener());

function reordersOf(queryClient: QueryClient): Reorders {
  const epoch = sessionEpoch(queryClient);
  let state = reorders.get(queryClient);
  if (!state || state.epoch !== epoch) {
    // A drain of the session before sees its epoch has gone and does nothing more.
    state = { epoch, running: false, wanted: null, shown: null, failed: new Set() };
    reorders.set(queryClient, state);
    changed(queryClient);
  }
  return state;
}

function pendingOrder(queryClient: QueryClient): string[] | null {
  const state = reorders.get(queryClient);
  return state && state.epoch === sessionEpoch(queryClient) ? state.shown : null;
}

/** Sends the wanted orders one at a time, the latest only, until nothing is wanted; then reads the list again. */
async function drain(queryClient: QueryClient, state: Reorders) {
  const alive = () => sessionEpoch(queryClient) === state.epoch && reorders.get(queryClient) === state;
  state.running = true;
  let last: string[] | null = null;
  let failure: "rooms_changed" | "failed" | null = null;
  try {
    while (state.wanted && alive()) {
      const ids = state.wanted;
      state.wanted = null;
      last = ids;
      ensureOk(await api.PUT("/api/v1/room-order", { body: { roomIds: ids } }));
    }
  } catch (error) {
    failure = refusalOf(error) === "rooms_changed" ? "rooms_changed" : "failed";
  }
  if (!alive()) return; // the session this belonged to is over: nothing of it reaches the next
  state.running = false;
  state.wanted = null;
  state.shown = null;
  if (!failure && last) {
    const saved = last;
    // Keeps what the entry knows (a live change read meanwhile) and puts the saved order on it until the read below lands.
    queryClient.setQueryData<Room[]>(roomKeys.list, (rooms) => (rooms ? inOrder(rooms, saved) : rooms));
  }
  changed(queryClient);
  void invalidateRooms(queryClient);
  if (failure) state.failed.forEach((tell) => tell(failure));
}

/**
 * Moves rooms. The new order is shown at once, but only as an overlay on the server's list (see useRooms), and sent.
 * Presses that come while a request is on its way are folded into one next request with the latest order, so the server
 * never sees two orders race; the queue belongs to the session, not to the screen. A request that fails, whatever the
 * reason, takes the overlay away (the list is the server's last known one, and is read again) and `onFailed` is told why.
 */
export function useReorderRooms(onFailed: (reason: "rooms_changed" | "failed") => void) {
  const queryClient = useQueryClient();
  const callback = useRef(onFailed);
  useEffect(() => {
    callback.current = onFailed;
  });
  useEffect(() => {
    const tell = (reason: "rooms_changed" | "failed") => callback.current(reason);
    const state = reordersOf(queryClient);
    state.failed.add(tell);
    return () => void state.failed.delete(tell);
  }, [queryClient]);

  return (ids: string[]) => {
    const state = reordersOf(queryClient);
    state.shown = ids;
    state.wanted = ids;
    changed(queryClient);
    if (!state.running) void drain(queryClient, state);
  };
}

/** Adds a room. Throws a ServerMessage with the contract's code when the server refuses. */
export function useAddRoom() {
  const queryClient = useQueryClient();
  const mutation = useMutation({
    mutationFn: async (name: string) => ensureOk(await api.POST("/api/v1/rooms", { body: { name } })),
    onSettled: () => invalidateRooms(queryClient),
  });
  return mutation.mutateAsync;
}

export function useRenameRoom(roomId: string) {
  const queryClient = useQueryClient();
  const mutation = useMutation({
    mutationFn: async (name: string) => ensureOk(await api.PATCH("/api/v1/rooms/{roomId}", { params: { path: { roomId } }, body: { name } })),
    onSettled: () => invalidateRooms(queryClient),
  });
  return mutation.mutateAsync;
}

export function useRemoveRoom() {
  const queryClient = useQueryClient();
  const mutation = useMutation({
    mutationFn: async (roomId: string) => {
      const res = await api.DELETE("/api/v1/rooms/{roomId}", { params: { path: { roomId } } });
      if (res.error !== undefined) throw serverError(res.error, res.response.status);
    },
    onSettled: () => invalidateRooms(queryClient),
  });
  return mutation.mutateAsync;
}

