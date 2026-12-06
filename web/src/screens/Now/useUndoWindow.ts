import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { ServerMessage } from "../../api/serverMessage";
import { useSessionEpoch } from "../../session/queries";
import {
  laidIn,
  nowSections,
  refusalOf,
  useOccurrenceWrites,
  type Now,
  type NowEntry,
  type NowSection,
  type OccurrenceAction,
} from "../../tasks/queries";

export type Kind = "done" | "discarded";

/**
 * A row inside its undo window: this window's own, never read from the server. `order` is the ids of its section as
 * they were shown when the member acted, so that the row stays where it was whatever the lists say meanwhile.
 */
export type PendingRow = { entry: NowEntry; section: NowSection; order: readonly string[]; kind: Kind; leaving: boolean };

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

const rowOf = (id: string) => document.querySelector<HTMLElement>(`[data-row-id="${id}"]`);

const noRows: Record<string, PendingRow> = {};

type Track = {
  undoing: boolean;
  timer?: ReturnType<typeof setTimeout>;
  leaveTimer?: ReturnType<typeof setTimeout>;
};

export type UndoWindow = {
  /** The three lists, with the rows in their undo window laid in the places they were. */
  items: Record<NowSection, Item[]>;
  complete: (entry: NowEntry, section: NowSection) => void;
  discard: (entry: NowEntry, section: NowSection) => void;
  undo: (id: string) => void;
};

/**
 * Complete, discard and undo on Now, for this window only.
 *
 * The request is sent at once (see `useOccurrenceWrites`: what was asked for is laid over Now until a read made after
 * the answer says otherwise). The row stays on screen for the undo window as an entry of this local list, in the place
 * it was, then folds away. The list is not server data: it is only what this window did in the last 6 seconds, and it
 * dies with the screen or the session.
 *
 * One press, one request: `busy` is read and set in the same breath as the press, because the second press of a double
 * click arrives before the screen has been drawn again. A row is busy from its press until its request settles, and
 * again from Undo until the undo settles.
 */
export function useUndoWindow(
  now: Now | undefined,
  say: {
    onActed: (id: string, kind: Kind, title: string) => void;
    onBack: (id: string, title: string) => void;
    /** The row has gone, by its window ending or by a refusal: what was said about it goes too. */
    onLeft: (id: string) => void;
    onNote: (note: Note | null) => void;
  },
): UndoWindow {
  const writes = useOccurrenceWrites();
  const epoch = useSessionEpoch();
  const [state, setState] = useState<{ epoch: number; rows: Record<string, PendingRow> }>({ epoch, rows: {} });
  // A new session starts with an empty window: nothing of the last one is shown.
  const rows = state.epoch === epoch ? state.rows : noRows;
  const tracks = useRef(new Map<string, Track>());
  const busy = useRef(new Set<string>());
  const focusAfter = useRef<(() => HTMLElement | null) | null>(null);
  const callbacks = useRef(say);
  const rowsNow = useRef(rows);
  const epochNow = useRef(epoch);
  const mounted = useRef(true);
  const setRows = useCallback(
    (next: (rows: Record<string, PendingRow>) => Record<string, PendingRow>) =>
      setState((was) => {
        const base = was.epoch === epochNow.current ? was.rows : noRows;
        const rows = next(base);
        return rows === base && was.epoch === epochNow.current ? was : { epoch: epochNow.current, rows };
      }),
    [],
  );
  const items = useMemo(() => {
    const out = {} as Record<NowSection, Item[]>;
    const pending = Object.entries(rows);
    for (const section of nowSections) {
      const list: Item[] = (now?.[section] ?? []).filter((entry) => !(entry.occurrence_id in rows)).map((entry) => ({ entry }));
      const mine = pending
        .filter(([, row]) => row.section === section)
        .map(([id, row]) => ({ id, item: { entry: row.entry, pending: row }, order: row.order }));
      out[section] = mine.length ? laidIn(list, (item) => item.entry.occurrence_id, mine) : list;
    }
    return out;
  }, [now, rows]);
  const itemsNow = useRef(items);
  useEffect(() => {
    callbacks.current = say;
    rowsNow.current = rows;
    itemsNow.current = items;
  });

  useEffect(() => {
    const target = focusAfter.current;
    if (!target) return;
    focusAfter.current = null;
    target()?.focus();
  });

  /** Forgets every window and its timers: at the end of the screen, and when the session changes. */
  const forgetAll = useCallback(() => {
    tracks.current.forEach((track) => {
      clearTimeout(track.timer);
      clearTimeout(track.leaveTimer);
    });
    tracks.current.clear();
    busy.current.clear();
  }, []);
  useEffect(() => {
    mounted.current = true;
    return () => {
      mounted.current = false;
      forgetAll();
    };
  }, [forgetAll]);
  useEffect(() => {
    if (epochNow.current === epoch) return;
    epochNow.current = epoch;
    forgetAll();
  }, [epoch, forgetAll]);

  /** Whether an answer that comes now still belongs here: the screen is still drawn, in the session that asked. */
  const current = (startedIn: number) => mounted.current && epochNow.current === startedIn;

  const drop = useCallback(
    (id: string) => {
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
    },
    [setRows],
  );

  /** A message the server gave for an answer a member should hear about: a limit, a busy server, too late; otherwise ours. */
  const noteFor = useCallback((error: unknown): Note | null => {
    const refusal = refusalOf(error);
    if (refusal === "cannot_undo") return { kind: "tooLate" };
    // A limit, or a server that is busy for a moment: its own translated words.
    if ((refusal === "too_many_requests" || refusal === "too_many_tasks" || refusal === "unavailable") && error instanceof ServerMessage) {
      return { kind: "message", text: error.message };
    }
    if (refusal === "occurrence_not_open" || refusal === "occurrence_not_found") return null; // what is true is shown, and Now is read again
    return { kind: "failed" };
  }, []);

  const leave = useCallback(
    (id: string) => {
      const finish = () => {
        callbacks.current.onLeft(id); // a discarded row leaves no trace, not even in the reader's announcements
        drop(id);
      };
      if (reducedMotion()) return finish();
      setRows((rows) => (rows[id] ? { ...rows, [id]: { ...rows[id]!, leaving: true } } : rows));
      const track = tracks.current.get(id);
      if (track) track.leaveTimer = setTimeout(finish, leaveMs());
    },
    [drop, setRows],
  );

  const start = useCallback(
    (action: OccurrenceAction, entry: NowEntry, section: NowSection) => {
      const id = entry.occurrence_id;
      if (busy.current.has(id) || id in rowsNow.current) return; // one press, one request
      busy.current.add(id);
      callbacks.current.onNote(null);
      const startedIn = epochNow.current;
      const order = itemsNow.current[section].map((item) => item.entry.occurrence_id);
      const kind: Kind = action === "complete" ? "done" : "discarded";
      const track: Track = { undoing: false };
      tracks.current.set(id, track);
      track.timer = setTimeout(() => leave(id), undoMs());
      setRows((rows) => ({ ...rows, [id]: { entry, section, order, kind, leaving: false } }));
      callbacks.current.onActed(id, kind, entry.title);
      // The Discard key has just gone: put focus on its replacement.
      if (action === "discard") focusAfter.current = () => rowOf(id)?.querySelector<HTMLElement>("[data-undo]") ?? null;
      void writes.act(action, entry, section, order).then((outcome) => {
        if (!current(startedIn) || outcome.kind === "ended") return;
        if (outcome.kind !== "refused") {
          if (!track.undoing) busy.current.delete(id);
          return;
        }
        // The intent now says what the refusal means (see useOccurrenceWrites): the row shows that, and Now is read again.
        busy.current.delete(id);
        if (tracks.current.get(id) === track) drop(id);
        callbacks.current.onLeft(id);
        callbacks.current.onNote(noteFor(outcome.error));
      });
    },
    [writes, drop, leave, noteFor, setRows],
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
      tracks.current.delete(id);
      setRows((rows) => {
        const rest = { ...rows };
        delete rest[id];
        return rest;
      });
      callbacks.current.onBack(id, row.entry.title);
      const startedIn = epochNow.current;
      // The row is back at once; the undo follows the request that made the row, so the server never sees them out of order.
      void writes.undo(id).then((outcome) => {
        if (!current(startedIn) || outcome.kind === "ended") return;
        busy.current.delete(id);
        if (outcome.kind !== "refused") return;
        callbacks.current.onLeft(id);
        callbacks.current.onNote(noteFor(outcome.error));
      });
    },
    [writes, noteFor, setRows],
  );

  return {
    items,
    complete: (entry, section) => start("complete", entry, section),
    discard: (entry, section) => start("discard", entry, section),
    undo,
  };
}
