import { keepPreviousData, queryOptions, useMutation, useQueryClient, type QueryClient } from "@tanstack/react-query";
import { api } from "../api/client";
import type { components } from "../api/gen/schema";
import { ensureOk, serverError } from "../api/request";
import { isExpectedRefusal } from "../api/serverMessage";
import { invalidateEntries, memberKey } from "../lib/queryKeys";

export type Item = components["schemas"]["Item"];
export type ItemRow = components["schemas"]["ItemRow"];
export type SearchResults = components["schemas"]["SearchResults"];

/** The longest search the server takes. */
export const searchLimit = 120;

/** Names are what members typed, not text the server made: none of these entries depends on the language. */
export const itemKeys = {
  inPlace: (placeId: string) => memberKey("any", "items", placeId),
  one: (itemId: string) => memberKey("any", "item", itemId),
  search: (q: string) => memberKey("any", "search", q),
  expiring: memberKey("any", "expiring-items"),
  low: memberKey("any", "low-items"),
};

/**
 * Each read of items is numbered when it starts, and what it returns remembers its number, so that a count sent from
 * this device can tell whether what the entry holds was read before or after the server answered it (see counting.ts).
 */
let readsStarted = 0;
const readNumbers = new WeakMap<object, number>();

export const readsSoFar = () => readsStarted;
export const readNumberOf = (data: object | undefined) => (data ? (readNumbers.get(data) ?? 0) : 0);

async function numbered<T extends object>(read: () => Promise<T>): Promise<T> {
  const number = (readsStarted += 1);
  const data = await read();
  readNumbers.set(data, number);
  return data;
}

/** The items of a place as far as they were read: the server gives them a page at a time, in name order. */
export type PlaceItems = {
  items: ItemRow[];
  pages: number;
  more: boolean;
  /** The marked item this read went looking for. */
  mark: string | null;
};

/** How far a place's list is to be read: not in the key, so that reading further keeps what is on screen. */
type Wanted = { pages: number; mark: string | null };
const wanted = new WeakMap<QueryClient, Map<string, Wanted>>();

export function wantedOf(queryClient: QueryClient, placeId: string): Wanted {
  const places = wanted.get(queryClient) ?? new Map<string, Wanted>();
  wanted.set(queryClient, places);
  const found = places.get(placeId) ?? { pages: 1, mark: null };
  places.set(placeId, found);
  return found;
}

/** Whether the marked item is in this place, further down than what was read. */
async function isIn(placeId: string, itemId: string, signal: AbortSignal) {
  const res = await api.GET("/api/v1/items/{itemId}", { params: { path: { itemId } }, signal });
  return res.data?.place_id === placeId;
}

/**
 * Every read starts from the first page and follows the cursors, so that a change anywhere in the list is taken in. It
 * reads the pages asked for, and on to the marked item when there is one.
 */
/** A refusal (a 4xx: the thing is gone) is the answer, shown at once; only a failure is worth asking again. */
const retry = (failures: number, error: unknown) => !isExpectedRefusal(error) && failures < 3;

export const itemsQuery = (placeId: string) =>
  queryOptions({
    queryKey: itemKeys.inPlace(placeId),
    queryFn: ({ client, signal }) =>
      numbered(async (): Promise<PlaceItems> => {
        const { pages, mark } = wantedOf(client, placeId);
        const found = new Map<string, ItemRow>();
        let cursor: string | undefined;
        let read = 0;
        let chasing: boolean | undefined;
        for (;;) {
          const page = ensureOk(
            await api.GET("/api/v1/places/{placeId}/items", {
              params: { path: { placeId }, query: cursor ? { cursor } : {} },
              signal,
            }),
          );
          for (const item of page.items) found.set(item.id, item);
          cursor = page.next_cursor;
          read += 1;
          if (!cursor) break;
          if (read < pages) continue;
          if (!mark || found.has(mark)) break;
          chasing ??= await isIn(placeId, mark, signal);
          if (!chasing) break;
        }
        return { items: [...found.values()], pages: read, more: !!cursor, mark };
      }),
    structuralSharing: false,
    retry,
    // The live connection keeps it current, and a reconnect refetches it.
    staleTime: 60_000,
  });

export const itemQuery = (itemId: string) =>
  queryOptions({
    queryKey: itemKeys.one(itemId),
    queryFn: ({ signal }) =>
      numbered(async () => ensureOk(await api.GET("/api/v1/items/{itemId}", { params: { path: { itemId } }, signal }))),
    structuralSharing: false,
    retry,
    staleTime: 60_000,
  });

/** Each search has its own entry, so a late answer to an older search never replaces a newer one. */
export const searchQuery = (q: string) =>
  queryOptions({
    queryKey: itemKeys.search(q),
    queryFn: async ({ signal }): Promise<SearchResults> =>
      ensureOk(await api.GET("/api/v1/search", { params: { query: { q } }, signal })),
    enabled: q !== "",
    // The results on screen stay until the new ones are here.
    placeholderData: keepPreviousData,
    // The server limits searches: a refused one is not asked again by itself.
    retry: false,
    staleTime: 30_000,
  });

/** The lists of the whole household: what expires soon, and what is running low (numbered, for the counts). */
export const expiringQuery = () =>
  queryOptions({
    queryKey: itemKeys.expiring,
    queryFn: async ({ signal }) => ensureOk(await api.GET("/api/v1/expiring-items", { signal })),
    retry,
    staleTime: 60_000,
  });

export const lowQuery = () =>
  queryOptions({
    queryKey: itemKeys.low,
    queryFn: ({ signal }) => numbered(async () => ensureOk(await api.GET("/api/v1/low-items", { signal }))),
    structuralSharing: false,
    retry,
    staleTime: 60_000,
  });

const itemEntries = ["items", "item", "search", "expiring-items", "low-items"];

/** Reads again the items, the open item and the search results, by reads that start now. */
export function invalidateItems(queryClient: QueryClient) {
  return invalidateEntries(queryClient, {
    predicate: ({ queryKey }) => queryKey[0] === "member" && itemEntries.includes(queryKey[2] as string),
  });
}

/** The live messages `items.changed` and `places.changed` carry nothing: the entries are out of date. */
export function applyItemsChanged(queryClient: QueryClient) {
  void invalidateItems(queryClient);
}

/**
 * As the writes about places: networkMode "always", so that offline they fail at once into the screen's note, and the
 * write is over when the server has answered, not when the lists have been read again.
 */
function useItemWrite<T, R>(write: (variables: T) => Promise<R>) {
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: write,
    onSettled: () => {
      void invalidateItems(queryClient);
    },
    networkMode: "always",
  }).mutateAsync;
}

export const useAddItem = () =>
  useItemWrite(async (body: components["schemas"]["CreateItemRequest"]) =>
    ensureOk(await api.POST("/api/v1/items", { body })),
  );

export const useUpdateItem = () =>
  useItemWrite(async ({ itemId, body }: { itemId: string; body: components["schemas"]["UpdateItemRequest"] }) =>
    ensureOk(await api.PATCH("/api/v1/items/{itemId}", { params: { path: { itemId } }, body })),
  );

export const useMoveItem = () =>
  useItemWrite(async ({ itemId, placeId }: { itemId: string; placeId: string }) =>
    ensureOk(
      await api.PUT("/api/v1/items/{itemId}/place", { params: { path: { itemId } }, body: { place_id: placeId } }),
    ),
  );

export const useDeleteItem = () =>
  useItemWrite(async (itemId: string) => {
    const res = await api.DELETE("/api/v1/items/{itemId}", { params: { path: { itemId } } });
    if (res.error !== undefined) throw serverError(res.error, res.response.status);
  });
