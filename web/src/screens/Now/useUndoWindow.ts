import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { ServerMessage } from "../../api/serverMessage";
import {
  nowSections,
  refusalOf,
  useOccurrenceActions,
  type Now,
  type NowEntry,
  type NowSection,
  type OccurrenceAction,
  type Spot,
} from "../../tasks/queries";

export type Kind = "done" | "discarded";

/** A row inside its undo window: this window's own, never read from the server. */
export type PendingRow = { spot: Spot; kind: Kind; leaving: boolean };

/** What the row list shows: the server's entry, or the entry waiting out its undo window. */
export type Item = { entry: NowEntry; pending?: PendingRow };

/** A plain note the screen shows, said once, until the next action. */
export type Note = { kind: "message"; text: string } | { kind: "tooLate" } | { kind: "failed" };

/** How long a done or discarded row waits for an Undo: the same 6 seconds the bar takes to run down. */
function undoMs() {
  const value = parseFloat(getComputedStyle(document.documentElement).getPropertyValue("--motion-undo"));
  return value > 0 ? value : 6000;
}
function leaveMs() {
  const value = parseFloat(getComputedStyle(document.documentElement).getPropertyValue("--motion-leave"));
  return value > 0 ? value : 260;
}
const reducedMotion = () => typeof window.matchMedia === "function" && window.matchMedia("(prefers-reduced-motion: reduce)").matches;

/** What the keyboard should land on once the screen has been drawn again. */
type FocusTarget = () => HTMLElement | null;

const rowOf = (id: string) => document.querySelector<HTMLElement>(`[data-row-id="${id}"]`);

/** Where focus goes when a row leaves: the next row's check, else the previous one's, else its section's heading. */
function neighbour(row: HTMLElement): HTMLElement | null {
  const open = (el: Element | null) => (el instanceof HTMLElement && el.dataset.rowId && !el.hasAttribute("data-pending") ? el : null);
  const find = (step: "nextElementSibling" | "previousElementSibling") => {
    let at = row[step];
    while (at && !open(at)) at = at[step];
    return at as HTMLElement | null;
  };
  const near = find("nextElementSibling") ?? find("previousElementSibling");
  if (near) return near.querySelector<HTMLElement>("input[type=checkbox], a");
  const heading = row.closest("section")?.querySelector<HTMLElement>("h2");
  if (heading) heading.tabIndex = -1;
  return heading ?? null;
}

type Track = {
  /** Whether the request that made the row settled well (true) or was refused (false). */
  first: Promise<boolean>;
  undoing: boolean;
  timer?: ReturnType<typeof setTimeout>;
  leaveTimer?: ReturnType<typeof setTimeout>;
};

export type UndoWindow = {
  /** The three lists, with the rows in their undo window laid in the places they were. */
  items: Record<NowSection, Item[]>;
  complete: (entry: NowEntry, section: NowSection, index: number) => void;
  discard: (entry: NowEntry, section: NowSection, index: number) => void;
  undo: (id: string) => void;
};

/**
 * Complete, discard and undo on Now, for this window only.
 *
 * The request is sent at once and the entry is taken out of the cache at once (see `useOccurrenceActions`); the row stays
 * on screen for the undo window as an entry of this local list, in the place it was, then folds away. The list is not
 * server data: it is only what this window did in the last 6 seconds, and it dies with the screen.
 *
 * One press, one request: `busy` is read and set in the same breath as the press, because the second press of a double
 * click arrives before the screen has been drawn again. A row is busy from its press until its request settles, and
 * again from Undo until the undo settles.
 */
export function useUndoWindow(
  now: Now | undefined,
  say: {
    onActed: (kind: Kind, title: string) => void;
    onBack: (title: string) => void;
    onLeft: () => void;
    onNote: (note: Note | null) => void;
  },
): UndoWindow {
  const actions = useOccurrenceActions();
  const [rows, setRows] = useState<Record<string, PendingRow>>({});
  const tracks = useRef(new Map<string, Track>());
  const busy = useRef(new Set<string>());
  const focusAfter = useRef<FocusTarget | null>(null);
  const callbacks = useRef(say);
  const rowsNow = useRef(rows);
  useEffect(() => {
    callbacks.current = say;
    rowsNow.current = rows;
  });

  useEffect(() => {
    const target = focusAfter.current;
    if (!target) return;
    focusAfter.current = null;
    target()?.focus();
  });

  useEffect(() => {
    const all = tracks.current;
    return () => {
      all.forEach((track) => {
        clearTimeout(track.timer);
        clearTimeout(track.leaveTimer);
      });
    };
  }, []);

  const drop = useCallback((id: string) => {
    const track = tracks.current.get(id);
    clearTimeout(track?.timer);
    clearTimeout(track?.leaveTimer);
    tracks.current.delete(id);
    setRows((rows) => {
      if (!(id in rows)) return rows;
      const rest = { ...rows };
      delete rest[id];
      return rest;
    });
  }, []);

  /** A message the server gave for a refusal that a member should hear about: a limit. Anything else is just read again. */
  const noteFor = useCallback((error: unknown): Note | null => {
    const refusal = refusalOf(error);
    if (refusal === "cannot_undo") return { kind: "tooLate" };
    if ((refusal === "too_many_requests" || refusal === "too_many_tasks") && error instanceof ServerMessage) return { kind: "message", text: error.message };
    if (refusal === "occurrence_not_open" || refusal === "occurrence_not_found") return null; // Now is read again and shows the truth
    return { kind: "failed" };
  }, []);

  const leave = useCallback(
    (id: string) => {
      const row = rowOf(id);
      const hadFocus = !!row && row.contains(document.activeElement);
      const finish = () => {
        if (hadFocus) {
          const target = row ? neighbour(row) : null;
          focusAfter.current = () => (target?.isConnected ? target : null);
        }
        callbacks.current.onLeft(); // a discarded row leaves no trace, not even in the reader's announcements
        drop(id);
      };
      if (reducedMotion()) return finish();
      setRows((rows) => (rows[id] ? { ...rows, [id]: { ...rows[id]!, leaving: true } } : rows));
      const track = tracks.current.get(id);
      if (track) track.leaveTimer = setTimeout(finish, leaveMs());
    },
    [drop],
  );

  const start = useCallback(
    (action: OccurrenceAction, entry: NowEntry, section: NowSection, index: number) => {
      const id = entry.occurrence_id;
      if (busy.current.has(id) || id in rowsNow.current) return; // one press, one request
      busy.current.add(id);
      callbacks.current.onNote(null);
      const { spot: taken, sent } = actions.act(action, id);
      const spot = taken ?? { entry, section, index };
      const kind: Kind = action === "complete" ? "done" : "discarded";
      const track: Track = {
        undoing: false,
        first: sent.then(
          () => {
            if (!track.undoing) busy.current.delete(id);
            return true;
          },
          (error: unknown) => {
            busy.current.delete(id);
            // Nothing is put back by hand: Now is read again and shows the truth. Only a request that never reached the
            // server leaves the row where it was, since there is nothing to read that would bring it back.
            const note = noteFor(error);
            if (refusalOf(error) === "failed") actions.putBack(spot);
            drop(id);
            callbacks.current.onNote(note);
            return false;
          },
        ),
      };
      tracks.current.set(id, track);
      track.timer = setTimeout(() => leave(id), undoMs());
      setRows((rows) => ({ ...rows, [id]: { spot, kind, leaving: false } }));
      callbacks.current.onActed(kind, entry.title);
      // The Discard key has just gone: put focus on its replacement.
      if (action === "discard") focusAfter.current = () => rowOf(id)?.querySelector<HTMLElement>("[data-undo]") ?? null;
    },
    [actions, drop, leave, noteFor],
  );

  const undo = useCallback(
    (id: string) => {
      const row = rowsNow.current[id];
      const track = tracks.current.get(id);
      if (!row || !track || track.undoing || row.leaving) return; // one press, one request
      track.undoing = true;
      busy.current.add(id); // until the undo settles
      clearTimeout(track.timer);
      callbacks.current.onNote(null);
      const el = rowOf(id);
      if (el?.contains(document.activeElement)) {
        const selector = row.kind === "discarded" ? "[data-discard]" : "input[type=checkbox]";
        focusAfter.current = () => rowOf(id)?.querySelector<HTMLElement>(selector) ?? null;
      }
      actions.putBack(row.spot); // the row is back at once
      tracks.current.delete(id);
      setRows((rows) => {
        const rest = { ...rows };
        delete rest[id];
        return rest;
      });
      callbacks.current.onBack(row.spot.entry.title);
      // The undo follows the request that made the row, so that the server never sees them out of order.
      void track.first.then(async (settledWell) => {
        if (!settledWell) return busy.current.delete(id); // that request was refused: nothing to undo, and Now has been read again
        try {
          await actions.undo(id);
        } catch (error) {
          callbacks.current.onNote(noteFor(error));
        } finally {
          busy.current.delete(id);
        }
      });
    },
    [actions, noteFor],
  );

  const items = useMemo(() => {
    const out = {} as Record<NowSection, Item[]>;
    const pending = Object.values(rows);
    for (const section of nowSections) {
      const list: Item[] = (now?.[section] ?? [])
        .filter((entry) => !(entry.occurrence_id in rows))
        .map((entry) => ({ entry }));
      // Each row waiting out its window goes back where it was; the earliest places first, so that they keep their order.
      const mine = pending.filter((row) => row.spot.section === section).sort((a, b) => a.spot.index - b.spot.index);
      for (const row of mine) list.splice(Math.min(row.spot.index, list.length), 0, { entry: row.spot.entry, pending: row });
      out[section] = list;
    }
    return out;
  }, [now, rows]);

  return {
    items,
    complete: (entry, section, index) => start("complete", entry, section, index),
    discard: (entry, section, index) => start("discard", entry, section, index),
    undo,
  };
}
