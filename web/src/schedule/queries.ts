import { queryOptions, useQuery } from "@tanstack/react-query";
import { api } from "../api/client";
import { ServerMessage } from "../api/serverMessage";
import type { components } from "../api/gen/schema";
import { useLanguage } from "../i18n";
import type { Language } from "../i18n/languages";
import type { QueryClient } from "@tanstack/react-query";
import { invalidateEntries, memberKey } from "../lib/queryKeys";

export type Schedule = components["schemas"]["Schedule"];

const PREVIEW = "schedule-preview";

export const scheduleKeys = {
  /** The text is made by the server in the current language, so the language is part of the key. */
  preview: (language: Language, schedule: Schedule, taskId?: string) =>
    taskId ? memberKey(language, PREVIEW, schedule, taskId) : memberKey(language, PREVIEW, schedule),
};

/**
 * The server's plain-language restatement of a schedule, with its next dates. A query, not a mutation: nothing is saved.
 * With `taskId` (a task being edited) the dates are the ones saving this schedule on that task would give.
 */
export const schedulePreviewQuery = (language: Language, schedule: Schedule, taskId?: string) =>
  queryOptions({
    queryKey: scheduleKeys.preview(language, schedule, taskId),
    retry: false,
    queryFn: async () => {
      const res = await api.POST("/api/v1/schedule/preview", { body: schedule, ...(taskId ? { params: { query: { taskId } } } : {}) });
      if (res.data) return res.data;
      if (res.error?.message) throw new ServerMessage(res.error.message, res.response.status);
      throw new Error("no answer");
    },
  });

export function useSchedulePreview(schedule: Schedule, taskId?: string) {
  return useQuery(schedulePreviewQuery(useLanguage(), schedule, taskId));
}

/**
 * A task's open occurrence decides the dates its preview gives, so when tasks change, the previews made for an existing
 * task (the ones with a `taskId`) are read again, with the same protection against a read that started before the
 * change as Now. A preview of a new task depends on no task and is left alone.
 */
export const invalidateSchedulePreviewsOfTasks = (queryClient: QueryClient) =>
  invalidateEntries(queryClient, {
    predicate: ({ queryKey }) => queryKey[0] === "member" && queryKey[2] === PREVIEW && queryKey.length === 5,
  });
