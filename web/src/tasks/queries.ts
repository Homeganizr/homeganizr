import { useCallback, useMemo, useSyncExternalStore } from "react";
import { hashKey, queryOptions, useMutation, useQuery, useQueryClient, type QueryClient } from "@tanstack/react-query";
import { sessionEpoch, useSessionEpoch } from "../session/queries";
import { api } from "../api/client";
import { ensureOk, serverError } from "../api/request";
import { ServerMessage } from "../api/serverMessage";
import type { components } from "../api/gen/schema";
import { invalidateEntries, memberKey } from "../lib/queryKeys";
import { invalidateSchedulePreviewsOfTasks } from "../schedule/queries";

export type Now = components["schemas"]["Now"];
export type NowEntry = components["schemas"]["NowEntry"];
export type Upcoming = components["schemas"]["Upcoming"];
export type UpcomingDay = components["schemas"]["UpcomingDay"];
export type UpcomingEntry = components["schemas"]["UpcomingEntry"];
/** An entry of Upcoming that is its task's open occurrence: the one that can be completed, discarded or undone. */
export type ActionableEntry = UpcomingEntry & { occurrence_id: string };
export type Task = components["schemas"]["Task"];
/** What saving answers: the task, and the day it first shows on Now when that is a later day. */
export type SavedTask = components["schemas"]["SavedTask"];
export type TaskInput = components["schemas"]["TaskInput"];

/** The three lists of Now, in the order the screen shows them. */
export const nowSections = ["due_today", "still_open", "any_time"] as const;
export type NowSection = (typeof nowSections)[number];

export const taskKeys = {
  /**
   * What is on Now. It holds what members typed (titles, names) and dates, never text the server made, so it does not
   * depend on the language ("any").
   */
  now: memberKey("any", "now"),
  /** What is coming up: typed text and dates only, like Now. */
  upcoming: memberKey("any", "upcoming"),
  /** Every task entry: the prefix of `one`, to find them all. */
  tasks: memberKey("any", "task"),
  /** One task, as the editor reads it. */
  one: (taskId: string) => memberKey("any", "task", taskId),
};

/** A refusal the server made on purpose (a 4xx) will not change by asking again. */
function retryUnlessRefused(failures: number, error: unknown) {
  // The status is on every error that came from an answer, with the server's words or without (a gateway's page).
  const status = typeof error === "object" && error !== null && "status" in error && typeof error.status === "number" ? error.status : 0;
  if (status >= 400 && status < 500) return false;
  return failures < 2;
}

/**
 * Each read of Now is numbered when it starts, and the snapshot it returns remembers its number, so that what this
 * window has asked for can be told apart from what a read says (see the writes below). The entry turns off structural
 * sharing for this: a read that returns the same lists still stores its own snapshot.
 */
let readsStarted = 0;
const readNumber = new WeakMap<object, number>();

export const nowQuery = () =>
  queryOptions({
    queryKey: taskKeys.now,
    queryFn: async ({ signal }): Promise<Now> => {
      const number = (readsStarted += 1);
      const now = ensureOk(await api.GET("/api/v1/now", { signal }));
      readNumber.set(now, number);
      return now;
    },
    structuralSharing: false,
    // Read again when the window comes back to the front (the day may have turned), and after any live signal.
    staleTime: 0,
    retry: retryUnlessRefused,
  });

export const upcomingQuery = () =>
  queryOptions({
    queryKey: taskKeys.upcoming,
    queryFn: async ({ signal }): Promise<Upcoming> => {
      const number = (readsStarted += 1);
      const upcoming = ensureOk(await api.GET("/api/v1/upcoming", { signal }));
      readNumber.set(upcoming, number);
      return upcoming;
    },
    structuralSharing: false,
    staleTime: 0,
    // Not kept once the screen is left: a snapshot shown again later could predate what this window did meanwhile.
    gcTime: 0,
    retry: retryUnlessRefused,
  });

/** What is coming up: the server's snapshot, with what this window has asked for laid over it, as for Now. */
export function useUpcoming() {
  const queryClient = useQueryClient();
  useSessionEpoch();
  const intents = useSyncExternalStore(
    (listener) => subscribe(queryClient, listener),
    () => intentsOf(queryClient),
  );
  const select = useCallback((upcoming: Upcoming) => withUpcomingIntents(upcoming, intents), [intents]);
  return useQuery({ ...upcomingQuery(), select });
}

/**
 * What is on Now: the server's snapshot, as GET /now returned it, with what this window has asked for laid over it
 * while that is newer than the snapshot (the entry itself is never written: see Intent).
 */
export function useNow() {
  const queryClient = useQueryClient();
  useSessionEpoch(); // what a session that ended asked for is not shown to the next
  const intents = useSyncExternalStore(
    (listener) => subscribe(queryClient, listener),
    () => intentsOf(queryClient),
  );
  const select = useCallback((now: Now) => withIntents(now, intents), [intents]);
  return useQuery({ ...nowQuery(), select });
}

/**
 * One task for the editor. Read afresh each time the editor opens (not kept once it closes), so that the form starts
 * from what is true now; once open, the form never takes anything from a later read.
 */
export const taskQuery = (taskId: string | undefined) =>
  queryOptions({
    queryKey: taskKeys.one(taskId ?? ""),
    enabled: taskId !== undefined,
    queryFn: async ({ signal }): Promise<Task> =>
      ensureOk(await api.GET("/api/v1/tasks/{taskId}", { params: { path: { taskId: taskId ?? "" } }, signal })),
    gcTime: 0,
    staleTime: 0,
    retry: retryUnlessRefused,
    refetchOnWindowFocus: false,
  });

/** The task being edited; nothing is asked for when there is none (a new task). */
export const useTask = (taskId: string | undefined) => useQuery(taskQuery(taskId));

export const invalidateNow = (queryClient: QueryClient) => invalidateEntries(queryClient, { queryKey: taskKeys.now, exact: true });
export const invalidateUpcoming = (queryClient: QueryClient) => invalidateEntries(queryClient, { queryKey: taskKeys.upcoming, exact: true });

/** The live message `tasks.changed` carries nothing: Now, Upcoming and the open tasks are read again. */
export function applyTasksChanged(queryClient: QueryClient) {
  void invalidateNow(queryClient);
  void invalidateUpcoming(queryClient);
  void invalidateEntries(queryClient, { queryKey: taskKeys.tasks })
  void invalidateSchedulePreviewsOfTasks(queryClient);
}

/**
 * Lays `extra` rows into `list` near where each was shown: after the nearest row that came before it in `order` and is
 * still in the list, else before the nearest one that came after it, else at the end it was nearest to. The order of
 * the rest is never changed, so the server's order stands.
 */
export function laidIn<T>(list: T[], idOf: (item: T) => string, extra: { id: string; item: T; order: readonly string[] }[]): T[] {
  let out = list.filter((item) => !extra.some((one) => one.id === idOf(item)));
  for (const { id, item, order } of extra) {
    const at = order.indexOf(id);
    const ids = out.map(idOf);
    const before = order.slice(0, Math.max(at, 0)).reverse().map((other) => ids.indexOf(other)).find((j) => j >= 0);
    const after = order.slice(at + 1).map((other) => ids.indexOf(other)).find((j) => j >= 0);
    const j = before !== undefined ? before + 1 : after !== undefined ? after : at <= 0 ? 0 : out.length;
    out = [...out.slice(0, j), item, ...out.slice(j)];
  }
  return out;
}

export type OccurrenceAction = "complete" | "discard";

/** The screens that list occurrences. */
export type Surface = "now" | "upcoming";

/**
 * What this window has asked the server to do with one occurrence, laid over every snapshot of Now while it is newer
 * than the snapshot (the rooms' order follows the same rule, see `web/src/rooms/queries.ts`):
 *
 * - while a complete, a discard or an undo of it is waiting or on its way, the intent wins, whatever snapshot lands;
 * - once the last of them has settled, it still wins over a snapshot read no later than that (`after`, how many reads
 *   had started when it settled): a read that started before the server answered cannot tell the end of the story;
 * - a read that started after is the server's word, and the intent stops counting; a failed read never takes it away.
 *
 * A refusal turns the intent into what the refusal says is true (an undo refused: the task stays done; an action
 * refused because the task was handled elsewhere: it is gone; refused for any other reason: it is still open), so the
 * screen is right even before Now has been read again.
 */
type Intent = {
  /** The entry as it was shown, and where: to lay it back when the snapshot lacks it. */
  entry: NowEntry | ActionableEntry;
  /** The screen it was acted on from: it is only laid back on that one. */
  surface: Surface;
  /** Where on that screen: a section of Now, or a date of Upcoming. */
  group: string;
  order: readonly string[];
  want: "gone" | "open";
  /** Writes about it waiting or on their way. */
  inFlight: number;
  /** How many reads had started when the last write about it settled; null until one has. */
  after: number | null;
};

/** The intents of this window, one store per query client and session (not per screen: a write outlives its screen). */
type Writes = {
  epoch: number;
  /** Replaced, never changed in place, so that it can be a snapshot for useSyncExternalStore. */
  intents: ReadonlyMap<string, Intent>;
  /** The writes about each occurrence, one after the other: whether the last one was carried out. */
  tails: Map<string, Promise<boolean>>;
  /**
   * The Now screens of this session that want to hear of a refusal, to say so: whichever is drawn when the answer comes,
   * not only the one that sent the request (the member may have left Now and come back meanwhile).
   */
  refused: Set<(occurrenceId: string, error: unknown) => void>;
};
const writes = new WeakMap<QueryClient, Writes>();
const listeners = new WeakMap<QueryClient, Set<() => void>>();
const noIntents: ReadonlyMap<string, Intent> = new Map();

function subscribe(queryClient: QueryClient, listener: () => void) {
  const set = listeners.get(queryClient) ?? new Set();
  listeners.set(queryClient, set);
  set.add(listener);
  return () => void set.delete(listener);
}
const notify = (queryClient: QueryClient) => listeners.get(queryClient)?.forEach((listener) => listener());

/**
 * An intent that has stopped counting is forgotten, with its chain of writes, as soon as a read that started after its
 * last write has landed: what it said is now in the snapshot, and nothing waits on it any more.
 */
const pruning = new WeakSet<QueryClient>();
function prune(queryClient: QueryClient, number: number) {
  const state = writes.get(queryClient);
  if (!state || state.epoch !== sessionEpoch(queryClient)) return;
  const done = [...state.intents].filter(([, intent]) => intent.inFlight === 0 && intent.after !== null && intent.after < number).map(([id]) => id);
  if (done.length === 0) return;
  const intents = new Map(state.intents);
  for (const id of done) {
    intents.delete(id);
    state.tails.delete(id);
  }
  state.intents = intents;
  notify(queryClient);
}
function watchReads(queryClient: QueryClient) {
  if (pruning.has(queryClient)) return;
  pruning.add(queryClient);
  queryClient.getQueryCache().subscribe((event) => {
    if (event.type !== "updated" || event.action.type !== "success" || (event.query.queryHash !== nowHash && event.query.queryHash !== upcomingHash)) return;
    const number = readNumber.get(event.query.state.data as object);
    if (number !== undefined) prune(queryClient, number);
  });
}
const nowHash = hashKey(taskKeys.now);
const upcomingHash = hashKey(taskKeys.upcoming);

function writesOf(queryClient: QueryClient): Writes {
  watchReads(queryClient);
  const epoch = sessionEpoch(queryClient);
  let state = writes.get(queryClient);
  if (!state || state.epoch !== epoch) {
    // The writes of the session before see their epoch has gone and do nothing more.
    state = { epoch, intents: noIntents, tails: new Map(), refused: new Set() };
    writes.set(queryClient, state);
    notify(queryClient);
  }
  return state;
}

export function intentsOf(queryClient: QueryClient): ReadonlyMap<string, Intent> {
  const state = writes.get(queryClient);
  return state && state.epoch === sessionEpoch(queryClient) ? state.intents : noIntents;
}

function change(queryClient: QueryClient, state: Writes, id: string, patch: (intent: Intent) => Partial<Intent>) {
  const intent = state.intents.get(id);
  if (!intent) return;
  state.intents = new Map(state.intents).set(id, { ...intent, ...patch(intent) });
  notify(queryClient);
}

/** Whether an intent still counts over this snapshot. */
const counts = (intent: Intent, now: object) => intent.inFlight > 0 || intent.after === null || (readNumber.get(now) ?? 0) <= intent.after;

/** The snapshot with the intents that still count laid over it. */
export function withIntents(now: Now, intents: ReadonlyMap<string, Intent>): Now {
  const live = [...intents].filter(([, intent]) => counts(intent, now));
  if (live.length === 0) return now;
  const out: Now = { ...now };
  const inServer = new Set(nowSections.flatMap((section) => now[section].map((entry) => entry.occurrence_id)));
  for (const section of nowSections) {
    const list = now[section].filter((entry) => intents.get(entry.occurrence_id)?.want !== "gone" || !counts(intents.get(entry.occurrence_id)!, now));
    const back = live
      .filter(([id, intent]) => intent.want === "open" && intent.surface === "now" && intent.group === section && !inServer.has(id))
      .map(([id, intent]) => ({ id, item: intent.entry as NowEntry, order: intent.order }));
    out[section] = back.length ? laidIn(list, (entry) => entry.occurrence_id, back) : list;
  }
  return out;
}

/**
 * The snapshot of Upcoming with the intents that still count laid over it: an entry being completed or discarded is
 * gone, and one brought back by an undo, acted on from Upcoming, is laid back on its date where it was.
 */
export function withUpcomingIntents(upcoming: Upcoming, intents: ReadonlyMap<string, Intent>): Upcoming {
  const live = [...intents].filter(([, intent]) => counts(intent, upcoming));
  if (live.length === 0) return upcoming;
  const gone = new Set(live.filter(([, intent]) => intent.want === "gone").map(([id]) => id));
  const inServer = new Set(upcoming.days.flatMap((day) => day.entries.map((entry) => entry.occurrence_id)));
  const back = live.filter(([id, intent]) => intent.want === "open" && intent.surface === "upcoming" && !inServer.has(id));
  const dates = new Set([...upcoming.days.map((day) => day.date), ...back.map(([, intent]) => intent.group)]);
  const days = [...dates]
    .sort()
    .map((date): UpcomingDay => {
      const entries = (upcoming.days.find((day) => day.date === date)?.entries ?? []).filter((entry) => !entry.occurrence_id || !gone.has(entry.occurrence_id));
      const mine = back.filter(([, intent]) => intent.group === date).map(([id, intent]) => ({ id, item: intent.entry as ActionableEntry, order: intent.order }));
      return { date, entries: mine.length ? laidIn<UpcomingEntry>(entries, (entry) => entry.occurrence_id ?? "", mine) : entries };
    })
    .filter((day) => day.entries.length > 0);
  return { ...upcoming, days };
}

/** How a write ended, for the screen: carried out, refused (with why), not sent (the write it followed was refused), or its session is over. */
export type Outcome = { kind: "ok"; /** The date of the next occurrence a complete or a discard of a repeating task set, when one follows. */ nextDate?: string } | { kind: "refused"; error: unknown } | { kind: "skipped" } | { kind: "ended" };

/** Sends it; for a complete or a discard, answers with the date of the next occurrence it set, if one follows. */
async function post(path: "complete" | "discard" | "undo", occurrenceId: string): Promise<string | undefined> {
  const params = { params: { path: { occurrenceId } } };
  if (path === "undo") {
    const res = await api.POST("/api/v1/occurrences/{occurrenceId}/undo", params);
    if (res.error !== undefined) throw serverError(res.error, res.response.status);
    return undefined;
  }
  const res =
    path === "complete"
      ? await api.POST("/api/v1/occurrences/{occurrenceId}/complete", params)
      : await api.POST("/api/v1/occurrences/{occurrenceId}/discard", params);
  if (res.error !== undefined) throw serverError(res.error, res.response.status);
  return res.data?.next_date;
}

/**
 * Sends one write after the ones before it about the same occurrence, and when it settles: counts it out, turns a
 * refusal into what it says is true, and reads Now again. Nothing happens if the session has changed meanwhile, before
 * the request is sent or after it is answered.
 */
function enqueue(
  queryClient: QueryClient,
  id: string,
  send: (previousCarriedOut: boolean) => Promise<{ sent: false } | { sent: true; nextDate?: string }>,
  onRefused: (error: unknown) => Intent["want"] | null,
): Promise<Outcome> {
  const state = writesOf(queryClient);
  const alive = () => sessionEpoch(queryClient) === state.epoch && writes.get(queryClient) === state;
  const before = state.tails.get(id) ?? Promise.resolve(true);
  const outcome = before
    .then(async (carriedOut): Promise<Outcome> => {
      if (!alive()) return { kind: "ended" };
      try {
        const done = await send(carriedOut);
        return done.sent ? { kind: "ok", ...(done.nextDate ? { nextDate: done.nextDate } : {}) } : { kind: "skipped" };
      } catch (error) {
        return { kind: "refused", error };
      }
    })
    .then((outcome): Outcome => {
      if (!alive()) return { kind: "ended" }; // the session this belonged to is over: nothing of it reaches the next
      const want = outcome.kind === "refused" ? onRefused(outcome.error) : null;
      change(queryClient, state, id, (intent) => ({ inFlight: intent.inFlight - 1, after: readsStarted, ...(want ? { want } : {}) }));
      void invalidateNow(queryClient);
      void invalidateUpcoming(queryClient);
      if (outcome.kind === "refused") state.refused.forEach((tell) => tell(id, outcome.error));
      return outcome;
    });
  state.tails.set(
    id,
    outcome.then((done) => done.kind === "ok"),
  );
  return outcome;
}

/**
 * Complete, discard and undo. Each is one request, sent at once (an undo waits for the write it reverses, so that the
 * server never sees them out of order). The screen shows what was asked for at once, through the intents above; the
 * cache only ever holds what the server said. Writes are attempted even when the browser says it is offline, so that
 * a failure is told at once.
 *
 * One press, one request, across screens: an occurrence with a write waiting or on its way is busy (`isBusy`), read
 * from this session's writes, not from a screen, so that leaving Now and coming back cannot queue a second action.
 */
export function occurrenceWrites(queryClient: QueryClient) {
  return {
    isBusy: (occurrenceId: string) => (intentsOf(queryClient).get(occurrenceId)?.inFlight ?? 0) > 0,
    /** Hears of every refusal of a write of the current session, until the returned function is called. */
    onRefused(tell: (occurrenceId: string, error: unknown) => void): () => void {
      const { refused } = writesOf(queryClient);
      refused.add(tell);
      return () => void refused.delete(tell);
    },
    /** Completes or discards: the entry leaves Now at once. `order` is the ids of its section as shown, to lay it back in place. */
    act(action: OccurrenceAction, entry: NowEntry | ActionableEntry, group: string, order: readonly string[], surface: Surface = "now"): Promise<Outcome> {
      const state = writesOf(queryClient);
      const id = entry.occurrence_id;
      const inFlight = state.intents.get(id)?.inFlight ?? 0;
      state.intents = new Map(state.intents).set(id, { entry, surface, group, order, want: "gone", inFlight: inFlight + 1, after: null });
      notify(queryClient);
      return enqueue(
        queryClient,
        id,
        async () => ({ sent: true, nextDate: await post(action, id) }),
        // Handled elsewhere a moment before: it is not open. Anything else: it was not done, so it is still open.
        (error) => (["occurrence_not_open", "occurrence_not_found"].includes(refusalOf(error)) ? "gone" : "open"),
      );
    },
    /**
     * Undoes the last action on it: the entry is back on Now at once (where it was shown: `section`, `order`), and the
     * undo is sent once that action is answered. A refused action leaves no row to undo, so an action already
     * forgotten (see `prune`) was carried out.
     */
    undo(entry: NowEntry | ActionableEntry, group: string, order: readonly string[], surface: Surface = "now"): Promise<Outcome> {
      const state = writesOf(queryClient);
      const id = entry.occurrence_id;
      const intent = state.intents.get(id);
      state.intents = new Map(state.intents).set(
        id,
        intent ? { ...intent, want: "open", inFlight: intent.inFlight + 1 } : { entry, surface, group, order, want: "open", inFlight: 1, after: null },
      );
      notify(queryClient);
      return enqueue(
        queryClient,
        id,
        // The action it reverses was refused: there is nothing to undo, and that refusal has said what is true.
        async (carriedOut) => (carriedOut ? (await post("undo", id), { sent: true }) : { sent: false }),
        () => "gone", // not undone: it stays done or discarded
      );
    },
  };
}

export function useOccurrenceWrites() {
  const queryClient = useQueryClient();
  return useMemo(() => occurrenceWrites(queryClient), [queryClient]);
}

/** The occurrences with a write waiting or on their way in this session: their controls are busy. */
export function useBusyOccurrences(): ReadonlySet<string> {
  const queryClient = useQueryClient();
  useSessionEpoch();
  const intents = useSyncExternalStore(
    (listener) => subscribe(queryClient, listener),
    () => intentsOf(queryClient),
  );
  return useMemo(() => new Set([...intents].filter(([, intent]) => intent.inFlight > 0).map(([id]) => id)), [intents]);
}

/** Why a request about a task or an occurrence was refused, in the contract's terms; "failed" is anything else. */
export type TaskRefusal =
  | "invalid_title"
  | "invalid_notes"
  | "invalid_schedule"
  | "invalid_time_of_day"
  | "member_not_found"
  | "room_not_found"
  | "too_many_tasks"
  | "too_many_requests"
  | "task_not_found"
  | "occurrence_not_open"
  | "occurrence_not_found"
  | "cannot_undo"
  | "unavailable"
  | "failed";

const refusals: readonly string[] = [
  "invalid_title",
  "invalid_notes",
  "invalid_schedule",
  "invalid_time_of_day",
  "member_not_found",
  "room_not_found",
  "too_many_tasks",
  "too_many_requests",
  "task_not_found",
  "occurrence_not_open",
  "occurrence_not_found",
  "cannot_undo",
  "unavailable",
];

export function refusalOf(error: unknown): TaskRefusal {
  if (error instanceof ServerMessage && error.code && refusals.includes(error.code)) return error.code as TaskRefusal;
  // A limit may answer without the code this client knows: the status says enough.
  if (error instanceof ServerMessage && error.status === 429) return "too_many_requests";
  return "failed";
}

/**
 * Creates the task (no `taskId`) or replaces it (a PUT: every field is sent, a field left out is emptied). Throws a
 * ServerMessage when the server refuses. Now and the task are read again once it is saved.
 */
export function useSaveTask(taskId: string | undefined) {
  const queryClient = useQueryClient();
  const mutation = useMutation({
    mutationFn: async (body: TaskInput): Promise<SavedTask> =>
      taskId
        ? ensureOk(await api.PUT("/api/v1/tasks/{taskId}", { params: { path: { taskId } }, body }))
        : ensureOk(await api.POST("/api/v1/tasks", { body })),
    onMutate: () => ({ epoch: sessionEpoch(queryClient) }),
    onSuccess: (_task, _body, context) => {
      if (context.epoch !== sessionEpoch(queryClient)) return; // a session's late answer touches nothing of the next
      void invalidateNow(queryClient);
      void invalidateUpcoming(queryClient);
      if (taskId) void invalidateEntries(queryClient, { queryKey: taskKeys.one(taskId), exact: true });
    },
    networkMode: "always",
  });
  return mutation.mutateAsync;
}
