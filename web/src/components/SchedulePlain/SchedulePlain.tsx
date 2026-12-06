import { useQuery } from "@tanstack/react-query";
import { useTranslation } from "react-i18next";
import { api } from "../../api/client";
import { ServerMessage } from "../../api/serverMessage";
import type { components } from "../../api/gen/schema";
import { useLanguage } from "../../i18n";
import { useFormat } from "../../i18n/format";
import { Label } from "../Type/Type";
import styles from "./SchedulePlain.module.css";

export type Schedule = components["schemas"]["Schedule"];

/**
 * The server's plain-language restatement of a schedule, with its next dates. A query, not a mutation: nothing is
 * saved. The text is made by the server in the current language, so the language is part of the key: a
 * new language is a new question, whatever the cache or staleTime says.
 */
export function useSchedulePreview(schedule: Schedule) {
  const language = useLanguage();
  return useQuery({
    queryKey: ["schedule-preview", language, schedule],
    retry: false,
    queryFn: async () => {
      const res = await api.POST("/api/v1/schedule/preview", { body: schedule });
      if (res.data) return res.data;
      if (res.error?.message) throw new ServerMessage(res.error.message, res.response.status);
      throw new Error("no answer");
    },
  });
}

/** "2026-12-02" as that day in the local calendar, so no time zone shifts it. */
function toDate(day: string) {
  const [year, month, date] = day.split("-").map(Number);
  return new Date(year, month - 1, date);
}

/**
 * "In plain words": the sentence, its secondary note and the next dates, for a schedule.
 * The editor shows it under the schedule fields; the text comes from the server, in the current language.
 */
export function SchedulePlain({ schedule }: { schedule: Schedule }) {
  const { t } = useTranslation();
  const format = useFormat();
  const { data, error, isPending } = useSchedulePreview(schedule);
  // The server's own message when it gave one; otherwise (unreachable, or no answer) our plain sentence.
  const problem = error instanceof ServerMessage ? error.message : t("schedulePlain.unavailable");

  return (
    <div className={styles.plain}>
      <Label as="p" tint="magenta" className={styles.label}>
        {t("schedulePlain.label")}
      </Label>
      <div aria-live="polite" aria-atomic="true">
        {isPending ? (
          <p className={styles.dim}>{t("schedulePlain.loading")}</p>
        ) : error ? (
          <p className={styles.problem}>{problem}</p>
        ) : (
          <>
            <p className={styles.sentence}>{data.sentence}</p>
            {data.note && <p className={styles.note}>{data.note}</p>}
          </>
        )}
      </div>
      {!error && data && data.nextDates.length > 0 && (
        <div className={styles.preview}>
          <Label as="p">{t("schedulePlain.nextDates")}</Label>
          <ol className={styles.list}>
            {data.nextDates.map((day) => (
              <li key={day} className={styles.item}>
                <time dateTime={day}>{format.longDate(toDate(day))}</time>
              </li>
            ))}
          </ol>
        </div>
      )}
    </div>
  );
}
