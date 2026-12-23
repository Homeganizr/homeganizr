/**
 * Where a dropped place goes. The direction is read from the order the member saw (`seen`): a place dragged down the
 * list lands after the one it was dropped on, one dragged up lands before it. The result is that intent applied to the
 * list as it is now (`latest`). Returns null when there is nothing to send: a place that is gone has nowhere to land,
 * and a drop that changes nothing is no move.
 */
export function dropOrder(seen: string[], latest: string[], moved: string, target: string): string[] | null {
  const from = seen.indexOf(moved);
  const to = seen.indexOf(target);
  if (from < 0 || to < 0 || moved === target) return null;
  if (!latest.includes(moved) || !latest.includes(target)) return null;
  const others = latest.filter((id) => id !== moved);
  const at = others.indexOf(target) + (to > from ? 1 : 0);
  const next = [...others.slice(0, at), moved, ...others.slice(at)];
  return next.every((id, n) => id === latest[n]) ? null : next;
}
