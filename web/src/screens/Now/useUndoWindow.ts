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
export type PendingRow = {
  entry: NowEntry;
  section: NowSection;
  order: readonly string[];
  kind: Kind;
  leaving: boolean;
  /** The day the next occurrence of a repeating task was set for, once the server has answered; absent while it is awaited and when nothing follows. */
  nextDate?: string;
};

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
  /** The window has ended and the row is folding away: no answer joins it any more. Set in the same breath as the timer. */
  closed: boolean;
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
 * One press, one request: the guard is the session's own record of the writes waiting or on their way about the
 * occurrence (see `useOccurrenceWrites`), set in the same breath as the press, because the second press of a double click
 * arrives before the screen has been drawn again, and kept across screens, so that leaving Now and coming back cannot
 * queue a second action. Undo is guarded by its row: the row leaves the window in the same breath as the press.
 */
export function useUndoWindow(
  now: Now | undefined,
  say: {
    onActed: (id: string, kind: Kind, title: string) => void;
    /** The server's answer to a complete or a discard of a repeating task named the next date, while the row still waits out its window. */
    onNext: (id: string, nextDate: string) => void;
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
  const focusAfter = useRef<(() => HTMLElement | null) | null>(null);
  const callbacks = useRef(say);
  const rowsNow = useRef(rows);
  const epochNow = useRef(epoch);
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
  }, []);
  useEffect(() => {
    return () => forgetAll();
  }, [forgetAll]);
  useEffect(() => {
    if (epochNow.current === epoch) return;
    epochNow.current = epoch;
    forgetAll();
  }, [epoch, forgetAll]);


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
      const closing = tracks.current.get(id);
      if (closing) closing.closed = true;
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

  // A refusal of any write of this session, whichever screen sent it: its row leaves the window (the intent now says what
  // the refusal means, and Now is read again) and the member is told, here, on the Now screen they are looking at.
  useEffect(
    () =>
      writes.onRefused((id, error) => {
        drop(id);
        callbacks.current.onLeft(id);
        callbacks.current.onNote(noteFor(error));
      }),
    [writes, epoch, drop, noteFor],
  );

  const start = useCallback(
    (action: OccurrenceAction, entry: NowEntry, section: NowSection) => {
      const id = entry.occurrence_id;
      // One press, one request: busy while a write about it is waiting or on its way in this session (whatever screen
      // sent it), or while its row waits out its window.
      if (writes.isBusy(id) || id in rowsNow.current) return;
      callbacks.current.onNote(null);
      const order = itemsNow.current[section].map((item) => item.entry.occurrence_id);
      const kind: Kind = action === "complete" ? "done" : "discarded";
      const track: Track = { undoing: false, closed: false };
      tracks.current.set(id, track);
      track.timer = setTimeout(() => leave(id), undoMs());
      setRows((rows) => ({ ...rows, [id]: { entry, section, order, kind, leaving: false } }));
      callbacks.current.onActed(id, kind, entry.title);
      // The Discard key has just gone: put focus on its replacement.
      if (action === "discard") focusAfter.current = () => rowOf(id)?.querySelector<HTMLElement>("[data-undo]") ?? null;
      // A refusal is told through onRefused, below. The answer of a repeating task names its next date: it joins the row,
      // and what the reader was told, if the row is still waiting out its window (not undone, not gone).
      void writes.act(action, entry, section, order).then((outcome) => {
        if (outcome.kind !== "ok" || !outcome.nextDate) return;
        const nextDate = outcome.nextDate;
        if (tracks.current.get(id) !== track || track.undoing || track.closed) return;
        setRows((rows) => (rows[id] ? { ...rows, [id]: { ...rows[id]!, nextDate } } : rows));
        callbacks.current.onNext(id, nextDate);
      });
    },
    [writes, leave, setRows],
  );

  const undo = useCallback(
    (id: string) => {
      const row = rowsNow.current[id];
      const track = tracks.current.get(id);
      if (!row || !track || track.undoing || track.closed || row.leaving) return; // the window may have closed before the fold is drawn; one press, one request
      track.undoing = true;
      clearTimeout(track.timer);
      callbacks.current.onNote(null);
      tracks.current.delete(id);
      setRows((rows) => {
        const rest = { ...rows };
        delete rest[id];
        return rest;
      });
      callbacks.current.onBack(id, row.entry.title);
      // The row is back at once; the undo follows the request that made the row, so the server never sees them out of order.
      void writes.undo(row.entry, row.section, row.order); // a refusal is told through onRefused, below
    },
    [writes, setRows],
  );

  return {
    items,
    complete: (entry, section) => start("complete", entry, section),
    discard: (entry, section) => start("discard", entry, section),
    undo,
  };
}
