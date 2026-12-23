import type { components } from "../api/gen/schema";
import { cleanName } from "./placeName";

export type Place = components["schemas"]["Place"];

/** The most places a path may hold, Home included. */
export const pathLimit = 10;

/**
 * The tree's lookups, built once for each list: a list is never changed in place, and near the limit of places a scan
 * per row or per search result would grow with the square of their number.
 */
type Index = { byId: Map<string, Place>; children: Map<string, Place[]> };
const indexes = new WeakMap<readonly Place[], Index>();

function indexOf(places: readonly Place[]): Index {
  let index = indexes.get(places);
  if (!index) {
    index = { byId: new Map(), children: new Map() };
    for (const place of places) {
      index.byId.set(place.id, place);
      const parent = place.parent_id ?? "";
      const siblings = index.children.get(parent);
      if (siblings) siblings.push(place);
      else index.children.set(parent, [place]);
    }
    indexes.set(places, index);
  }
  return index;
}

export const homeOf = (places: readonly Place[]) => places.find((place) => place.parent_id === undefined);

export const childrenOf = (places: readonly Place[], id: string): Place[] => indexOf(places).children.get(id) ?? [];

/** The rooms: the places directly under Home. */
export function roomsOf(places: readonly Place[]): Place[] {
  const home = homeOf(places);
  return home ? childrenOf(places, home.id) : [];
}

/** The path from Home down to `id`, both included; empty when there is no such place. */
export function chainOf(places: readonly Place[], id: string): Place[] {
  const { byId } = indexOf(places);
  const chain: Place[] = [];
  for (let at = byId.get(id); at && chain.length <= places.length; at = byId.get(at.parent_id ?? "")) chain.unshift(at);
  return chain;
}

/** The id of the room `id` is in (itself, for a room); "" for Home and for a place that is not there. */
export const roomIdOf = (places: readonly Place[], id: string) => chainOf(places, id)[1]?.id ?? "";

/** How many places the longest path inside `id` holds, `id` included. */
export function heightOf(places: readonly Place[], id: string): number {
  return 1 + Math.max(0, ...childrenOf(places, id).map((child) => heightOf(places, child.id)));
}

/** Two places of one parent cannot have the same name, ignoring case. */
export const sameName = (a: string, b: string) => cleanName(a).toLowerCase() === cleanName(b).toLowerCase();

/** The place inside `id` that would meet its own name one level up, were `id` deleted. */
export function clashOnDelete(places: readonly Place[], id: string): Place | undefined {
  const parent = indexOf(places).byId.get(id)?.parent_id;
  if (parent === undefined) return undefined;
  const beside = childrenOf(places, parent).filter((place) => place.id !== id);
  return childrenOf(places, id).find((child) => beside.some((other) => sameName(other.name, child.name)));
}

/** The tree with the children of the parents in `orders` in that order; a child the order does not name goes last. */
export function withOrders(places: Place[], orders: ReadonlyMap<string, readonly string[]>): Place[] {
  if (orders.size === 0) return places;
  const rank = (place: Place) => {
    const at = orders.get(place.parent_id ?? "")?.indexOf(place.id) ?? -1;
    return at < 0 ? Number.MAX_SAFE_INTEGER : at;
  };
  // Stable: places of different parents, and places no order names, keep the server's order between them.
  const children = new Map<string, Place[]>();
  for (const place of places) {
    const key = place.parent_id ?? "";
    children.set(key, [...(children.get(key) ?? []), place]);
  }
  const walk = (key: string): Place[] =>
    [...(children.get(key) ?? [])].sort((a, b) => rank(a) - rank(b)).flatMap((place) => [place, ...walk(place.id)]);
  return walk("");
}

/** A path in one line, from Home down. */
export const pathText = (path: readonly { name: string }[]) => path.map((step) => step.name).join(" › ");
