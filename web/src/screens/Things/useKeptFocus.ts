import { useEffect, useRef, type FocusEvent } from "react";

type Focused = { place: string; key: string; order: readonly string[] };

/**
 * Keeps the keyboard on the list when the row it was on is taken away (removed or moved elsewhere): focus goes to the
 * same control of a neighbouring row (or to its `neighbourKey` control,
 * where pressing the same one there would do harm), or to `fallback`. Rows carry `data-place-id`, their controls `data-place-key`.
 * Spread the returned handlers on the list's container.
 */
export function useKeptFocus(order: readonly string[], fallback: () => void, neighbourKey?: string) {
  const container = useRef<HTMLDivElement>(null);
  const last = useRef<Focused | null>(null);
  const latestFallback = useRef(fallback);
  useEffect(() => {
    latestFallback.current = fallback;
  });
  const shown = order.join(",");

  useEffect(() => {
    const was = last.current;
    const now = shown.split(",");
    if (!was || now.includes(was.place)) return;
    last.current = null;
    const active = document.activeElement;
    if (active && active !== document.body) return; // focus is somewhere that still exists
    const at = was.order.indexOf(was.place);
    const neighbour = [...was.order.slice(at + 1), ...was.order.slice(0, at).reverse()].find((id) => now.includes(id));
    const control =
      neighbour &&
      container.current?.querySelector<HTMLElement>(
        `[data-place-id="${neighbour}"] [data-place-key="${neighbourKey ?? was.key}"]`,
      );
    if (control) control.focus();
    else latestFallback.current();
  }, [shown, neighbourKey]);

  return {
    ref: container,
    onFocus(event: FocusEvent) {
      const target = event.target as HTMLElement;
      const place = target.closest<HTMLElement>("[data-place-id]")?.dataset.placeId;
      last.current = place ? { place, key: target.dataset.placeKey ?? "", order } : null;
    },
    onBlur(event: FocusEvent) {
      if ((event.target as HTMLElement).isConnected) last.current = null; // a real move away, not a row that went
    },
  };
}
