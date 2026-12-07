import { queryOptions, useQuery } from "@tanstack/react-query";
import { api } from "../api/client";
import { ServerMessage } from "../api/serverMessage";
import type { components } from "../api/gen/schema";
import { useLanguage } from "../i18n";
import type { Language } from "../i18n/languages";
import type { QueryClient } from "@tanstack/react-query";
import { invalidateEntries, memberKey } from "../lib/queryKeys";

export type Schedule = components["schemas"]["Schedule"];
export type MissPolicy = components["schemas"]["MissPolicy"];

const PREVIEW = "schedule-preview";

export const scheduleKeys = {
  /** The text is made by the server in the current language, so the language is part of the key. */
  preview: (language: Language, schedule: Schedule, taskId?: string, missPolicy?: MissPolicy) =>
    taskId || missPolicy
      ? memberKey(language, PREVIEW, schedule, { ...(taskId ? { taskId } : {}), ...(missPolicy ? { missPolicy } : {}) })
      : memberKey(language, PREVIEW, schedule),
};

/**
 * One question to the server, outside the query cache: nothing cached or already on its way can answer it. For what
 * must be read after something changed (the first date of a task that was just saved).
 */
export async function readSchedulePreview(schedule: Schedule, taskId?: string, missPolicy?: MissPolicy, signal?: AbortSignal) {
  const query = { ...(taskId ? { taskId } : {}), ...(missPolicy ? { missPolicy } : {}) };
  const res = await api.POST("/api/v1/schedule/preview", { body: schedule, signal, ...(taskId || missPolicy ? { params: { query } } : {}) });
  if (res.data) return res.data;
  if (res.error?.message) throw new ServerMessage(res.error.message, res.response.status);
  throw new Error("no answer");
}

/**
 * The server's plain-language restatement of a schedule, with its next dates. A query, not a mutation: nothing is saved.
 * With `taskId` (a task being edited) the dates are the ones saving this schedule on that task would give. With
 * `missPolicy` they are the ones the task would have with that policy; left out, the server uses the task's own, or
 * the default of the schedule's kind.
 */
export const schedulePreviewQuery = (language: Language, schedule: Schedule, taskId?: string, missPolicy?: MissPolicy) =>
  queryOptions({
    queryKey: scheduleKeys.preview(language, schedule, taskId, missPolicy),
    retry: false,
    queryFn: ({ signal }) => readSchedulePreview(schedule, taskId, missPolicy, signal),
  });

export function useSchedulePreview(schedule: Schedule, taskId?: string, missPolicy?: MissPolicy) {
  return useQuery(schedulePreviewQuery(useLanguage(), schedule, taskId, missPolicy));
}

/**
 * A task's open occurrence decides the dates its preview gives, so when tasks change, the previews made for an existing
 * task (the ones with a `taskId`) are read again, with the same protection against a read that started before the
 * change as Now. A preview of a new task depends on no task and is left alone.
 */
export const invalidateSchedulePreviewsOfTasks = (queryClient: QueryClient) =>
  invalidateEntries(queryClient, {
    predicate: ({ queryKey }) =>
      queryKey[0] === "member" && queryKey[2] === PREVIEW && typeof queryKey[4] === "object" && queryKey[4] !== null && "taskId" in queryKey[4],
  });
