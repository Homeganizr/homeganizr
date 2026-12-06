import { useEffect, useRef } from "react";
import { queryOptions, useMutation, useQuery, useQueryClient, type QueryClient } from "@tanstack/react-query";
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

export const roomMutationKeys = {
  reorder: ["rooms", "reorder"] as const,
};

export const roomsQuery = () =>
  queryOptions({
    queryKey: roomKeys.list,
    queryFn: async ({ signal }): Promise<Room[]> => ensureOk(await api.GET("/api/v1/rooms", { signal })),
    // The live connection keeps it current, and a reconnect refetches it.
    staleTime: 60_000,
  });

export function useRooms() {
  return useQuery(roomsQuery());
}

/** Why a request about a room was refused, in the contract's terms; "failed" is anything else. */
export type RoomRefusal = "invalid_name" | "room_name_taken" | "too_many_rooms" | "room_not_found" | "rooms_changed" | "failed";

const refusals: readonly string[] = ["invalid_name", "room_name_taken", "too_many_rooms", "room_not_found", "rooms_changed"];

export function refusalOf(error: unknown): RoomRefusal {
  if (error instanceof ServerMessage && error.code && refusals.includes(error.code)) return error.code as RoomRefusal;
  return "failed";
}

/** How many reorder requests of this cache are on their way. While there is one, the local order wins over a live message. */
const reordering = new WeakMap<QueryClient, number>();
const reorderingCount = (queryClient: QueryClient) => reordering.get(queryClient) ?? 0;

/**
 * A live message carries the whole list: it replaces the entry. Applying it twice changes nothing. While this
 * device's own reorder is on its way the local order wins; the reorder's answer, or the refetch that follows a
 * refusal, brings the entry back in line with the server.
 */
export function applyRoomsChanged(queryClient: QueryClient, rooms: Room[]) {
  if (reorderingCount(queryClient) > 0) return;
  queryClient.setQueryData(roomKeys.list, rooms);
}

/** The rooms in the order of `ids`; a room missing from `ids` goes last, an id with no room is dropped. */
function inOrder(rooms: Room[], ids: string[]): Room[] {
  const byId = new Map(rooms.map((room) => [room.id, room]));
  const ordered = ids.flatMap((id) => byId.get(id) ?? []);
  const placed = new Set(ids);
  return [...ordered, ...rooms.filter((room) => !placed.has(room.id))];
}

const patchList = (queryClient: QueryClient, change: (rooms: Room[]) => Room[]) =>
  queryClient.setQueryData<Room[]>(roomKeys.list, (rooms) => (rooms ? change(rooms) : rooms));

/** Adds a room. Throws a ServerMessage with the contract's code when the server refuses. */
export function useAddRoom() {
  const queryClient = useQueryClient();
  const mutation = useMutation({
    mutationFn: async (name: string) => ensureOk(await api.POST("/api/v1/rooms", { body: { name } })),
    onSuccess: (room) => patchList(queryClient, (rooms) => (rooms.some((r) => r.id === room.id) ? rooms : [...rooms, room])),
  });
  return mutation.mutateAsync;
}

export function useRenameRoom(roomId: string) {
  const queryClient = useQueryClient();
  const mutation = useMutation({
    mutationFn: async (name: string) => ensureOk(await api.PATCH("/api/v1/rooms/{roomId}", { params: { path: { roomId } }, body: { name } })),
    onSuccess: (room) => patchList(queryClient, (rooms) => rooms.map((r) => (r.id === room.id ? room : r))),
    onError: (error) => {
      if (refusalOf(error) === "room_not_found") void queryClient.invalidateQueries({ queryKey: roomKeys.list });
    },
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
    onSuccess: (_, roomId) => patchList(queryClient, (rooms) => rooms.filter((r) => r.id !== roomId)),
    onError: (error) => {
      if (refusalOf(error) === "room_not_found") void queryClient.invalidateQueries({ queryKey: roomKeys.list });
    },
  });
  return mutation.mutateAsync;
}

/**
 * Moves rooms. The new order is shown at once (the cache is patched) and sent. Presses that come while a request is on
 * its way are folded into one next request with the latest order, so the server never sees two orders race. A request
 * that fails, whatever the reason, ends with the entry asked again from the server, and `onFailed` is told why.
 */
export function useReorderRooms(onFailed: (reason: "rooms_changed" | "failed") => void) {
  const queryClient = useQueryClient();
  const failed = useRef(onFailed);
  useEffect(() => {
    failed.current = onFailed; // the latest callback, read only when a request settles
  });
  const queue = useRef({ running: false, wanted: null as string[] | null });
  const mutation = useMutation({
    mutationKey: roomMutationKeys.reorder,
    mutationFn: async (roomIds: string[]) => ensureOk(await api.PUT("/api/v1/room-order", { body: { roomIds } })),
  });

  async function drain() {
    const state = queue.current;
    state.running = true;
    reordering.set(queryClient, reorderingCount(queryClient) + 1);
    try {
      while (state.wanted) {
        const ids = state.wanted;
        state.wanted = null;
        const saved = await mutation.mutateAsync(ids);
        if (!state.wanted) queryClient.setQueryData(roomKeys.list, saved);
      }
    } catch (error) {
      state.wanted = null;
      failed.current(refusalOf(error) === "rooms_changed" ? "rooms_changed" : "failed");
      reordering.set(queryClient, Math.max(0, reorderingCount(queryClient) - 1));
      state.running = false;
      await queryClient.invalidateQueries({ queryKey: roomKeys.list });
      return;
    }
    reordering.set(queryClient, Math.max(0, reorderingCount(queryClient) - 1));
    state.running = false;
  }

  return (ids: string[]) => {
    patchList(queryClient, (rooms) => inOrder(rooms, ids));
    queue.current.wanted = ids;
    if (!queue.current.running) void drain();
  };
}
