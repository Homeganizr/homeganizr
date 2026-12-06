import { queryOptions, useMutation, useQuery, useQueryClient, type QueryClient } from "@tanstack/react-query";
import { api } from "../api/client";
import { ensureOk, serverError } from "../api/request";
import { ServerMessage } from "../api/serverMessage";
import type { components } from "../api/gen/schema";
import { memberKey } from "../lib/queryKeys";

export type Now = components["schemas"]["Now"];
export type NowEntry = components["schemas"]["NowEntry"];
export type Task = components["schemas"]["Task"];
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
  /** Every task entry: the prefix of `one`, to find them all. */
  tasks: memberKey("any", "task"),
  /** One task, as the editor reads it. */
  one: (taskId: string) => memberKey("any", "task", taskId),
};

/** A refusal the server made on purpose (a 4xx) will not change by asking again. */
function retryUnlessRefused(failures: number, error: unknown) {
  if (error instanceof ServerMessage && error.status >= 400 && error.status < 500) return false;
  return failures < 2;
}

export const nowQuery = () =>
  queryOptions({
    queryKey: taskKeys.now,
    queryFn: async ({ signal }): Promise<Now> => ensureOk(await api.GET("/api/v1/now", { signal })),
    // Read again when the window comes back to the front (the day may have turned), and after any live signal.
    staleTime: 0,
    retry: retryUnlessRefused,
  });

export const useNow = () => useQuery(nowQuery());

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

/**
 * Marks the entries out of date and reads them again. Invalidating does not start a new read when one is already on
 * its way and holds no data yet (TanStack Query 5), and that read can predate the change; so a read on its way is
 * cancelled first, and the one that follows starts after.
 */
function invalidate(queryClient: QueryClient, queryKey: readonly unknown[], exact: boolean): Promise<void> {
  const entries = queryClient.getQueryCache().findAll({ queryKey, exact });
  const reading = entries.filter((entry) => entry.state.fetchStatus !== "idle");
  // Nothing on its way: mark them out of date at once.
  if (reading.length === 0) return queryClient.invalidateQueries({ queryKey, exact });
  return (async () => {
    await Promise.all(reading.map((entry) => entry.cancel({ silent: true })));
    await queryClient.invalidateQueries({ queryKey, exact, refetchType: "all" });
  })();
}

export const invalidateNow = (queryClient: QueryClient) => invalidate(queryClient, taskKeys.now, true);

/** The live message `tasks.changed` carries nothing: Now and the open tasks are read again. */
export function applyTasksChanged(queryClient: QueryClient) {
  void invalidateNow(queryClient);
  void invalidate(queryClient, taskKeys.tasks, false);
}

/** Where an entry was in Now when it was taken out. */
export type Spot = { entry: NowEntry; section: NowSection; index: number };

/**
 * Takes an entry out of the Now entry the moment the member acts on it (the optimistic part of complete and discard). The
 * entry is remembered with its place, so that the row can stay where it was for the undo window and go back if undone.
 * A read of Now on its way is cancelled: it started before the action and would put the entry back.
 */
export function takeFromNow(queryClient: QueryClient, occurrenceId: string): Spot | null {
  void queryClient.cancelQueries({ queryKey: taskKeys.now, exact: true });
  const now = queryClient.getQueryData<Now>(taskKeys.now);
  if (!now) return null;
  for (const section of nowSections) {
    const index = now[section].findIndex((entry) => entry.occurrence_id === occurrenceId);
    if (index < 0) continue;
    queryClient.setQueryData<Now>(taskKeys.now, { ...now, [section]: now[section].filter((_, at) => at !== index) });
    return { entry: now[section][index]!, section, index };
  }
  return null;
}

/** Puts an entry back where it was (the optimistic part of undo). Does nothing when it is there already. */
export function putBackInNow(queryClient: QueryClient, { entry, section, index }: Spot) {
  void queryClient.cancelQueries({ queryKey: taskKeys.now, exact: true });
  const now = queryClient.getQueryData<Now>(taskKeys.now);
  if (!now || nowSections.some((name) => now[name].some((other) => other.occurrence_id === entry.occurrence_id))) return;
  const list = [...now[section]];
  list.splice(Math.min(index, list.length), 0, entry);
  queryClient.setQueryData<Now>(taskKeys.now, { ...now, [section]: list });
}

export type OccurrenceAction = "complete" | "discard";

/**
 * Complete, discard and undo. Each is one request, sent at once. The first two take the entry out of Now before the
 * request is sent (see `act`); none of them puts anything back by hand when refused: Now is read again, and shows the
 * truth. Writes are attempted even when the browser says it is offline, so that a failure is told at once.
 */
export function useOccurrenceActions() {
  const queryClient = useQueryClient();
  const options = { networkMode: "always", onError: () => void invalidateNow(queryClient) } as const;

  const send = useMutation({
    ...options,
    mutationFn: async ({ action, occurrenceId }: { action: OccurrenceAction; occurrenceId: string }) => {
      const params = { params: { path: { occurrenceId } } };
      const res =
        action === "complete"
          ? await api.POST("/api/v1/occurrences/{occurrenceId}/complete", params)
          : await api.POST("/api/v1/occurrences/{occurrenceId}/discard", params);
      if (res.error !== undefined) throw serverError(res.error, res.response.status);
    },
  });
  const unsend = useMutation({
    ...options,
    mutationFn: async (occurrenceId: string) => {
      const res = await api.POST("/api/v1/occurrences/{occurrenceId}/undo", { params: { path: { occurrenceId } } });
      if (res.error !== undefined) throw serverError(res.error, res.response.status);
    },
  });

  return {
    /** Takes the entry out of Now and sends the request. `spot` is where the entry was; `sent` settles with the answer. */
    act(action: OccurrenceAction, occurrenceId: string): { spot: Spot | null; sent: Promise<void> } {
      const spot = takeFromNow(queryClient, occurrenceId);
      return { spot, sent: send.mutateAsync({ action, occurrenceId }) };
    },
    /** Puts the entry back in Now where it was (shown at once, before the undo is sent). */
    putBack: (spot: Spot) => putBackInNow(queryClient, spot),
    /** Sends the undo. */
    undo: (occurrenceId: string): Promise<void> => unsend.mutateAsync(occurrenceId),
  };
}

/** Why a request about a task or an occurrence was refused, in the contract's terms; "failed" is anything else. */
export type TaskRefusal =
  | "invalid_title"
  | "invalid_notes"
  | "invalid_schedule"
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
    mutationFn: async (body: TaskInput): Promise<Task> =>
      taskId
        ? ensureOk(await api.PUT("/api/v1/tasks/{taskId}", { params: { path: { taskId } }, body }))
        : ensureOk(await api.POST("/api/v1/tasks", { body })),
    onSuccess: () => {
      void invalidateNow(queryClient);
      if (taskId) void invalidate(queryClient, taskKeys.one(taskId), true);
    },
    networkMode: "always",
  });
  return mutation.mutateAsync;
}
