import { useEffect, useRef, useState } from "react";
import { useTranslation } from "react-i18next";
import { arrayMove } from "@dnd-kit/sortable";
import { dropOrder } from "../../places/dropOrder";
import { useReorderPlaces, type Place } from "../../places/queries";
import { childrenOf } from "../../places/tree";

export type Move = -1 | 1 | "first" | "last";

/**
 * Ordering the places inside a place, from a handle's arrow keys or by dropping a row. Holds the note shown when an
 * order could not be saved, which goes at the next successful change or the next fresh read of the list.
 */
export function useSiblingOrder(places: Place[] | undefined, readAt: number, say: (text: string) => void) {
  const { t } = useTranslation();
  const [note, setNote] = useState<"places_changed" | "failed" | null>(null);
  /** Reads of the list that landed since the note was shown: the first is the one the failure itself asked for. */
  const reads = useRef(0);
  const reorder = useReorderPlaces((reason) => {
    reads.current = 0;
    setNote(reason);
  });
  const lastRead = useRef(readAt);
  useEffect(() => {
    if (readAt === lastRead.current) return;
    lastRead.current = readAt;
    if (!note) return;
    reads.current += 1;
    if (reads.current >= 2) setNote(null);
  }, [readAt, note]);

  // Moving a row in the page can drop focus: it is put back on the handle once drawn.
  const [refocus, setRefocus] = useState<{ place: string } | null>(null);
  useEffect(() => {
    if (!refocus) return;
    document.querySelector<HTMLElement>(`[data-place-id="${refocus.place}"] [data-place-key="handle"]`)?.focus();
  }, [refocus]);

  function announce(ids: string[], moved: string) {
    const name = places?.find((place) => place.id === moved)?.name ?? "";
    say(t("places.ordered", { name, position: ids.indexOf(moved) + 1, total: ids.length }));
  }

  return {
    note,
    clearNote: () => setNote(null),
    move(place: Place, move: Move) {
      const ids = childrenOf(places ?? [], place.parent_id!).map((child) => child.id);
      const from = ids.indexOf(place.id);
      if (from < 0) return;
      const to =
        move === "first" ? 0 : move === "last" ? ids.length - 1 : Math.min(Math.max(from + move, 0), ids.length - 1);
      setRefocus({ place: place.id });
      if (to === from) return;
      const next = arrayMove(ids, from, to);
      setNote(null);
      reorder(place.parent_id!, next);
      announce(next, place.id);
    },
    /** `seen` is the order the member saw while dragging; the drop is applied to what is true now. */
    drop(parent: string, seen: string[], moved: string, target: string) {
      const latest = childrenOf(places ?? [], parent).map((child) => child.id);
      const next = dropOrder(seen, latest, moved, target);
      if (!next) return;
      setNote(null);
      reorder(parent, next);
      announce(next, moved);
    },
  };
}
