import { queryOptions, useQuery } from "@tanstack/react-query";
import { api } from "../api/client";
import { ServerMessage } from "../api/serverMessage";
import type { components } from "../api/gen/schema";
import { useLanguage } from "../i18n";
import type { Language } from "../i18n/languages";
import { memberKey } from "../lib/queryKeys";

export type Schedule = components["schemas"]["Schedule"];

export const scheduleKeys = {
  /** The text is made by the server in the current language, so the language is part of the key. */
  preview: (language: Language, schedule: Schedule, taskId?: string) =>
    taskId ? memberKey(language, "schedule-preview", schedule, taskId) : memberKey(language, "schedule-preview", schedule),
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
