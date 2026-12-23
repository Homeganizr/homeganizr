import { keepPreviousData, queryOptions, useMutation, useQueryClient, type QueryClient } from "@tanstack/react-query";
import { api } from "../api/client";
import type { components } from "../api/gen/schema";
import { ensureOk, serverError } from "../api/request";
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

export const itemsQuery = (placeId: string) =>
  queryOptions({
    queryKey: itemKeys.inPlace(placeId),
    queryFn: ({ signal }) =>
      numbered(async () =>
        ensureOk(await api.GET("/api/v1/places/{placeId}/items", { params: { path: { placeId } }, signal })),
      ),
    structuralSharing: false,
    // The live connection keeps it current, and a reconnect refetches it.
    staleTime: 60_000,
  });

export const itemQuery = (itemId: string) =>
  queryOptions({
    queryKey: itemKeys.one(itemId),
    queryFn: ({ signal }) =>
      numbered(async () => ensureOk(await api.GET("/api/v1/items/{itemId}", { params: { path: { itemId } }, signal }))),
    structuralSharing: false,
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

const itemEntries = ["items", "item", "search"];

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
