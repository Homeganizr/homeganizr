import { useEffect, useId, useRef, useState } from "react";
import { useTranslation } from "react-i18next";
import { useLanguage } from "../../i18n";
import { useLocation, useNavigate } from "react-router";
import { ServerMessage } from "../../api/serverMessage";
import { Button } from "../../components/Button/Button";
import { Chip } from "../../components/Chip/Chip";
import { EmptyState } from "../../components/EmptyState/EmptyState";
import { SectionHeader } from "../../components/SectionHeader/SectionHeader";
import { TaskCard } from "../../components/TaskCard/TaskCard";
import { UndoRow } from "../../components/UndoRow/UndoRow";
import { useFormat } from "../../i18n/format";
import { PageHead } from "../../shell/PageHead";
import { savedFor } from "../../tasks/backTarget";
import { weekdays } from "../../tasks/taskDraft";
import { useSingleShot } from "../../lib/useSingleShot";
import { useMe, useSessionEpoch } from "../../session/queries";
import { useBusyOccurrences, useNow, type NowEntry, type NowSection } from "../../tasks/queries";
import { useAnnouncer } from "../House/useAnnouncer";
import { useFocusRescue } from "./useFocusRescue";
import { useUndoWindow, type Item, type Note } from "./useUndoWindow";
import styles from "./NowScreen.module.css";

type AfterCompletion = Extract<NowEntry["schedule"], { kind: "afterCompletion" }>;
type Calendar = Extract<NowEntry["schedule"], { kind: "calendar" }>;

const housePath = "M8 1l7 6h-2v8H9v-4H7v4H3V7H1z";

/**
 * Now: what the household has to do, in the server's three lists and the server's order. A row can be completed or
 * discarded and stays in place for the undo window (see useUndoWindow); the title opens the task in the editor.
 */
export function NowScreen() {
  const { t } = useTranslation();
  const format = useFormat();
  const location = useLocation();
  const navigate = useNavigate();
  const now = useNow();
  const timeFormat = useMe().data?.member.time_format;
  // What is said and shown about the rows belongs to the session: nothing of one is announced or shown in the next.
  const epoch = useSessionEpoch();
  const { say, add, clear, region } = useAnnouncer(epoch);
  const [noted, setNoted] = useState<{ epoch: number; note: Note | { kind: "savedLater"; date: string } | null }>({ epoch, note: null });
  const note = noted.epoch === epoch ? noted.note : null;
  const epochNow = useRef(epoch);
  useEffect(() => {
    epochNow.current = epoch;
  });
  const setNote = (next: Note | { kind: "savedLater"; date: string } | null) => setNoted({ epoch: epochNow.current, note: next });
  const todayId = useId();
  const openId = useId();
  const anyId = useId();

  const busy = useBusyOccurrences();
  const area = useRef<HTMLDivElement>(null);
  useFocusRescue(area);
  const retry = useSingleShot();
  // The server's words for a failed read are in the language of the request: after a change of language they are
  // not shown (ours stand in), and the read is made again to get them in the new one.
  const language = useLanguage();
  const [languageChangedAt, setLanguageChangedAt] = useState(0);
  const lastLanguage = useRef(language);
  const failed = now.isError;
  const refetchNow = now.refetch;
  useEffect(() => {
    if (lastLanguage.current === language) return;
    lastLanguage.current = language;
    setLanguageChangedAt(Date.now());
    if (failed) void refetchNow();
  }, [language, failed, refetchNow]);

  // What the reader was last told, and about which row: it goes with that row, and only with it.
  const announced = useRef<string | null>(null);
  useEffect(() => {
    announced.current = null;
  }, [epoch]);
  const announce = (id: string, text: string) => {
    announced.current = id;
    say(text);
  };
  const today = now.data?.today;
  const rows = useUndoWindow(now.data, {
    onActed: (id, kind, title) =>
      announce(id, kind === "done" ? t("screens.now.doneAnnounce", { title }) : t("screens.now.discardedAnnounce", { title })),
    onNext: (id, nextDate) => {
      // Only the date is added to what was said at the press. A newer announcement about another row stays: this one is dropped.
      if (announced.current !== id) return;
      add(t("screens.now.nextOne", { date: format.shortDay(nextDate, today) }));
    },
    onBack: (id, title) => announce(id, t("screens.now.backAnnounce", { title })),
    onLeft: (id) => {
      if (announced.current !== id) return; // a more recent announcement about another row stays
      announced.current = null;
      clear();
    },
    onNote: setNote,
  });

  // The editor left a word: the task it saved is on a later day. Said once, and not again on a reload.
  const saved = savedFor(location.state);
  useEffect(() => {
    if (!saved) return;
    setNote({ kind: "savedLater", date: saved });
    navigate({ pathname: location.pathname, search: location.search }, { replace: true, state: null });
    // only the arrival: the state is gone from the location once it has been read
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [saved]);

  const from = location.pathname + location.search;

  /** "Every 2 weeks after it's done", with "Since Sat 28 Nov · " before it for a task still open from an earlier day. */
  function repeatMetaOf(section: NowSection, schedule: AfterCompletion, day: string | undefined) {
    const { every: count, unit } = schedule;
    if (section === "still_open" && day) {
      const date = format.shortDay(day, today);
      return unit === "days"
        ? t("screens.now.metaSinceEveryDays", { count, date })
        : unit === "weeks"
          ? t("screens.now.metaSinceEveryWeeks", { count, date })
          : unit === "months"
            ? t("screens.now.metaSinceEveryMonths", { count, date })
            : t("screens.now.metaSinceEveryYears", { count, date });
    }
    return unit === "days"
      ? t("screens.now.metaEveryDays", { count })
      : unit === "weeks"
        ? t("screens.now.metaEveryWeeks", { count })
        : unit === "months"
          ? t("screens.now.metaEveryMonths", { count })
          : t("screens.now.metaEveryYears", { count });
  }

  /** "every 3 months", "the 2nd, every 6 months": the rule of a calendar task, as a whole message per pattern. */
  function ruleOf({ rule }: Calendar) {
    const count = rule.every;
    if (rule.pattern === "interval") {
      return rule.unit === "days"
        ? t("screens.now.metaCalEveryDays", { count })
        : rule.unit === "weeks"
          ? t("screens.now.metaCalEveryWeeks", { count })
          : rule.unit === "months"
            ? t("screens.now.metaCalEveryMonths", { count })
            : t("screens.now.metaCalEveryYears", { count });
    }
    if (rule.pattern === "weekdays") {
      const names = weekdays.filter((day) => rule.weekdays.includes(day)).map((day) => format.weekdayAt(weekdays.indexOf(day)));
      return t("screens.now.metaCalWeekdays", { count, weekdays: format.list(names) });
    }
    if (rule.pattern === "dayOfMonth") return t("screens.now.metaCalDay", { count, day: format.dayOrdinal(rule.day) });
    const nth =
      rule.ordinal === "first"
        ? t("calendar.ordinalFirst")
        : rule.ordinal === "second"
          ? t("calendar.ordinalSecond")
          : rule.ordinal === "third"
            ? t("calendar.ordinalThird")
            : rule.ordinal === "fourth"
              ? t("calendar.ordinalFourth")
              : t("calendar.ordinalLast");
    return t("screens.now.metaCalNth", { count, nth, weekday: format.weekdayAt(weekdays.indexOf(rule.weekday)) });
  }

  /** The rule with its first letter capital ("Every 2 weeks"), and in a task still open, after "Since" and the date, as it is. */
  function calendarMetaOf(section: NowSection, schedule: Calendar, day: string | undefined) {
    const rule = ruleOf(schedule);
    if (section === "still_open" && day) return t("screens.now.metaSinceCalendar", { date: format.shortDay(day, today), rule });
    return format.upperFirst(rule);
  }

  function metaOf(section: NowSection, entry: NowEntry) {
    if (entry.schedule.kind === "calendar") return calendarMetaOf(section, entry.schedule, entry.date);
    if (entry.schedule.kind === "afterCompletion") return repeatMetaOf(section, entry.schedule, entry.date);
    if (section === "still_open" && entry.date) return t("screens.now.metaSince", { date: format.shortDay(entry.date, today) });
    if (section === "any_time") {
      return entry.date ? t("screens.now.metaBy", { date: format.shortDay(entry.date, today) }) : t("screens.now.metaWhenever");
    }
    return t("screens.now.metaToday");
  }

  function row(section: NowSection, { entry, pending }: Item) {
    const id = entry.occurrence_id;
    return (
      <TaskCard
        key={id}
        rowId={id}
        title={entry.title}
        time={entry.time_of_day && timeFormat ? { value: entry.time_of_day, label: format.time(entry.time_of_day, timeFormat) } : undefined}
        href={`/tasks/${entry.task_id}`}
        linkState={{ from }}
        meta={metaOf(section, entry)}
        chips={
          entry.assignee || entry.room ? (
            <>
              {entry.assignee ? <Chip variant="person" name={entry.assignee.name} color={entry.assignee.colour} /> : null}
              {entry.room ? <Chip variant="room" name={entry.room.name} /> : null}
            </>
          ) : undefined
        }
        status={pending ? (pending.kind === "done" ? "done-pending" : "discarded-pending") : "open"}
        leaving={pending?.leaving}
        // Brought back by Undo while its writes are still on their way: shown, but busy until they are answered.
        busy={!pending && busy.has(id)}
        // A pressed check only completes: taking a completion back is the Undo key's job.
        onCheckedChange={(checked) => {
          if (checked && !pending) rows.complete(entry, section);
        }}
        onDiscard={pending ? undefined : () => rows.discard(entry, section)}
        undo={
          pending ? (
            <UndoRow
              kind={pending.kind}
              name={pending.kind === "done" ? t("undo.nameDone", { title: entry.title }) : t("undo.nameDiscarded", { title: entry.title })}
              next={pending.nextDate ? t("screens.now.nextOne", { date: format.shortDay(pending.nextDate, today) }) : undefined}
              onUndo={() => rows.undo(id)}
            />
          ) : null
        }
      />
    );
  }

  function section(name: NowSection, id: string, title: string, noteText: string, always: boolean) {
    const items = rows.items[name];
    if (!items.length && !always) return null;
    return (
      <section className={styles.sect} aria-labelledby={id}>
        <SectionHeader id={id} title={title} note={noteText} />
        <ul className={styles.list}>
          {items.length ? (
            items.map((item) => row(name, item))
          ) : (
            <EmptyState as="li" title={t("screens.now.emptyTitle")} iconPath={housePath}>
              {t("screens.now.emptyText")}
            </EmptyState>
          )}
        </ul>
      </section>
    );
  }

  const todaySection = section("due_today", todayId, t("screens.now.todaySection"), today ? format.weekdayOfDay(today) : "", true);
  const openSection = section("still_open", openId, t("screens.now.openSection"), t("screens.now.openNote"), false);
  const anySection = section("any_time", anyId, t("screens.now.anySection"), t("screens.now.anyNote"), false);

  // The server's own words for a read it refused (it is in our language); a failure it did not explain has ours.
  const readMessage = now.isError && now.error instanceof ServerMessage && now.errorUpdatedAt >= languageChangedAt ? now.error.message : null;
  const tryAgain = (
    <Button size="sm" onClick={() => void retry(async () => void (await now.refetch()))}>
      {t("screens.now.retry")}
    </Button>
  );

  const noteText =
    note?.kind === "message"
      ? note.text
      : note?.kind === "tooLate"
        ? t("screens.now.tooLate")
        : note?.kind === "failed"
          ? t("screens.now.noteFailed")
          : note?.kind === "savedLater"
            ? t("screens.now.savedLater", { date: format.longDay(note.date) })
            : null;

  return (
    <>
      <PageHead
        eyebrow={today ? format.longDay(today) : undefined}
        title={t("screens.now.title")}
        sub={t("screens.now.sub")}
      />
      <div ref={area}>
        {region}
        <div className={styles.notes} role="status" aria-live="polite">{noteText ? <p className={styles.note}>{noteText}</p> : null}</div>

        {now.isPending ? <p className={styles.hint}>{t("screens.now.loading")}</p> : null}
        {now.isError && !now.data ? (
          <EmptyState title={readMessage ?? t("screens.now.loadFailed")} action={tryAgain} />
        ) : null}
        {/* A refresh the server refused (while the list is being brought up to date): the list stays, and the reason is said. */}
        {now.isError && now.data ? (
          <div className={styles.note} role="status">
            <p>{readMessage ?? t("screens.now.loadFailed")}</p>
            {tryAgain}
          </div>
        ) : null}

        {now.data && today ? (
          <div className={styles.board}>
            {todaySection}
            <div className={styles.rest}>
              {openSection}
              {anySection}
            </div>
          </div>
        ) : null}
      </div>
    </>
  );
}
