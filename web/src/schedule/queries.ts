import { queryOptions, useQuery } from "@tanstack/react-query";
import { api } from "../api/client";
import { ensureOk } from "../api/request";
import type { components } from "../api/gen/schema";
import { useLanguage } from "../i18n";
import type { Language } from "../i18n/languages";
import type { QueryClient } from "@tanstack/react-query";
import { invalidateEntries, memberKey } from "../lib/queryKeys";

export type Schedule = components["schemas"]["Schedule"];
export type MissPolicy = components["schemas"]["MissPolicy"];

const PREVIEW = "schedule-preview";

export const scheduleKeys = {
  /** Language changes start a new question. Time format changes refresh previews through `follows`. */
  preview: (language: Language, schedule: Schedule, taskId?: string, missPolicy?: MissPolicy, timeOfDay?: string) =>
    memberKey("follows", PREVIEW, schedule, { language, taskId, missPolicy, timeOfDay }),
};

/**
 * The server's plain-language restatement of a schedule, with its next dates. A query, not a mutation: nothing is saved.
 * With `taskId` (a task being edited) the dates are the ones saving this schedule on that task would give. With
 * `missPolicy` they are the ones the task would have with that policy; left out, the server uses the task's own, or
 * the default of the schedule's kind.
 */
export const schedulePreviewQuery = (language: Language, schedule: Schedule, taskId?: string, missPolicy?: MissPolicy, timeOfDay?: string) =>
  queryOptions({
    queryKey: scheduleKeys.preview(language, schedule, taskId, missPolicy, timeOfDay),
    meta: { languageInKey: true },
    retry: false,
    queryFn: async ({ signal }) => {
      return ensureOk(await api.POST("/api/v1/schedule/preview", { body: schedule, signal, params: { query: { taskId, missPolicy, timeOfDay } } }));
    },
  });

export function useSchedulePreview(schedule: Schedule, taskId?: string, missPolicy?: MissPolicy, timeOfDay?: string) {
  return useQuery(schedulePreviewQuery(useLanguage(), schedule, taskId, missPolicy, timeOfDay));
}

/**
 * A task's open occurrence decides the dates its preview gives, so when tasks change, the previews made for an existing
 * task (the ones with a `taskId`) are read again, with the same protection against a read that started before the
 * change as Now. A preview of a new task depends on no task and is left alone.
 */
export const invalidateSchedulePreviewsOfTasks = (queryClient: QueryClient) =>
  invalidateEntries(queryClient, {
    predicate: ({ queryKey }) =>
      queryKey[0] === "member" && queryKey[2] === PREVIEW && typeof queryKey[4] === "object" && queryKey[4] !== null && "taskId" in queryKey[4] && typeof queryKey[4].taskId === "string",
  });
