import { useId, useMemo, useRef } from "react";
import { useTranslation } from "react-i18next";
import { useLocation } from "react-router";
import { Button } from "../../components/Button/Button";
import { Chip } from "../../components/Chip/Chip";
import { EmptyState } from "../../components/EmptyState/EmptyState";
import { Heading, Label } from "../../components/Type/Type";
import { TaskCard } from "../../components/TaskCard/TaskCard";
import { UndoRow } from "../../components/UndoRow/UndoRow";
import { useFormat } from "../../i18n/format";
import { addDays, dayOfMonth, weeksAfter } from "../../lib/days";
import { useSingleShot } from "../../lib/useSingleShot";
import { useMe } from "../../session/queries";
import { PageHead } from "../../shell/PageHead";
import { upcomingKey, useBusyOccurrences, useUpcoming, type ActionableEntry, type UpcomingEntry } from "../../tasks/queries";
import { useScheduleWords } from "../../tasks/useScheduleWords";
import { useFocusRescue } from "../Now/useFocusRescue";
import { useReadFailure, useRowFeedback } from "../Now/useRowFeedback";
import { useUndoWindow, type Item, type Note } from "../Now/useUndoWindow";
import { UpcomingCalendar } from "./UpcomingCalendar";
import styles from "./UpcomingScreen.module.css";

const calendarPath = "M1 2h14v13H1zM3 6v7h10V6zM4 0h2v3H4zM10 0h2v3h-2z";
const noGroups: readonly string[] = [];

const isActionable = (entry: UpcomingEntry): entry is ActionableEntry => entry.actionable && entry.occurrence_id !== undefined;

/**
 * A row is its task on its date, whether it is the open occurrence or a projection: a projection that becomes the open
 * one (the one before it was done) or turns back into a projection (that was undone) stays the same row, and keeps the
 * keyboard's focus. The one exception is a row waiting out its undo window on the date where the next one of its task
 * already is (a task that repeats after completion, done a week early every week): the waiting row keeps the task's
 * name, and the next one is named by its occurrence beside it.
 */
const rowKeyOf = (entry: UpcomingEntry, pending: boolean, waitingTasks: ReadonlySet<string>) =>
  pending || !waitingTasks.has(entry.task_id) ? entry.task_id : `${entry.task_id}:${upcomingKey(entry)}`;
/** The row's name in the page (`data-row-id`): its key, with its date, since a task is on several dates. */
const rowIdOf = (date: string, key: string) => `${date}/${key}`;
/** Where the undo window finds a row waiting out its window, to focus its Undo. */
const pendingRowId = (entry: UpcomingEntry, date: string) => rowIdOf(date, entry.task_id);

const reducedMotion = () => typeof window.matchMedia === "function" && window.matchMedia("(prefers-reduced-motion: reduce)").matches;

/**
 * Upcoming: what is planned for the next five weeks, grouped by date, in the server's dates and the server's order. The
 * row that is a task's open occurrence can be completed or discarded early, and stays in place for the undo window as on
 * Now; every other row is a plain projection. The title opens the task in the editor, which returns here.
 */
export function UpcomingScreen() {
  const { t } = useTranslation();
  const format = useFormat();
  const words = useScheduleWords();
  const location = useLocation();
  const upcoming = useUpcoming();
  const timeFormat = useMe().data?.member.time_format;
  const { region, note, setNote, announce, add, clear, announcedRef } = useRowFeedback<Note>();
  const ids = useId();
  const headingId = (date: string) => `${ids}-h-${date}`;
  const subId = (date: string) => `${ids}-s-${date}`;

  const busy = useBusyOccurrences();
  const area = useRef<HTMLDivElement>(null);
  useFocusRescue(area);
  const retry = useSingleShot();
  const readMessage = useReadFailure(upcoming);

  const data = upcoming.data;
  const today = data?.today;
  const lists = useMemo(() => (data ? Object.fromEntries(data.days.map((day) => [day.date, day.entries])) : undefined), [data]);
  const rows = useUndoWindow<UpcomingEntry, string>(lists, noGroups, upcomingKey, "upcoming", {
    onActed: (id, kind, title) =>
      announce(id, kind === "done" ? t("screens.now.doneAnnounce", { title }) : t("screens.now.discardedAnnounce", { title })),
    onNext: (id, nextDate) => {
      if (announcedRef.current !== id) return;
      add(t("screens.now.nextOne", { date: format.shortDay(nextDate, today) }));
    },
    onBack: (id, title) => announce(id, t("screens.now.backAnnounce", { title })),
    onLeft: (id) => {
      if (announcedRef.current !== id) return;
      announcedRef.current = null;
      clear();
    },
    onNote: setNote,
  }, pendingRowId);

  const from = location.pathname + location.search;
  // Only the dates with something on them, the earliest first: a pending row keeps its date listed while its window runs.
  const dates = Object.keys(rows.items)
    .filter((date) => rows.items[date]!.length > 0)
    .sort();

  const awayWords = (date: string) => {
    if (!today) return null;
    const weeks = weeksAfter(today, date);
    return weeks === 0
      ? t("screens.upcoming.thisWeek")
      : weeks === 1
        ? t("screens.upcoming.nextWeek")
        : weeks === 2
          ? t("screens.upcoming.inTwoWeeks")
          : weeks === 3
            ? t("screens.upcoming.inThreeWeeks")
            : weeks === 4
              ? t("screens.upcoming.inFourWeeks")
              : weeks === 5
                ? t("screens.upcoming.inFiveWeeks")
                : null;
  };

  function metaOf(entry: UpcomingEntry) {
    const { schedule } = entry;
    if (schedule.kind === "calendar") return words.calendar(schedule);
    if (schedule.kind === "afterCompletion") return words.afterCompletion(schedule);
    return entry.deadline ? t("screens.upcoming.metaDeadline") : t("screens.upcoming.metaOneOff");
  }

  function row(date: string, { entry, pending }: Item<UpcomingEntry>, waitingTasks: ReadonlySet<string>) {
    const key = rowKeyOf(entry, !!pending, waitingTasks);
    const actionable = isActionable(entry) ? entry : null;
    const id = actionable?.occurrence_id;
    return (
      <TaskCard
        key={key}
        rowId={rowIdOf(date, key)}
        compact
        title={entry.title}
        time={entry.time_of_day && timeFormat ? { value: entry.time_of_day, label: format.time(entry.time_of_day, timeFormat) } : undefined}
        href={`/tasks/${entry.task_id}`}
        linkState={{ from }}
        meta={metaOf(entry)}
        chips={
          entry.assignee || entry.room ? (
            <>
              {entry.assignee ? <Chip variant="person" name={entry.assignee.name} color={entry.assignee.colour} /> : null}
              {entry.room ? <Chip variant="room" name={entry.room.name} /> : null}
            </>
          ) : undefined
        }
        plain={!actionable}
        checkLabel={t("screens.upcoming.doneEarly", { title: entry.title })}
        status={pending ? (pending.kind === "done" ? "done-pending" : "discarded-pending") : "open"}
        leaving={pending?.leaving}
        busy={!!id && !pending && busy.has(id)}
        // A pressed check only completes: taking a completion back is the Undo key's job.
        onCheckedChange={
          actionable
            ? (checked) => {
                if (checked && !pending) rows.complete(actionable, date);
              }
            : undefined
        }
        onDiscard={actionable && !pending ? () => rows.discard(actionable, date) : undefined}
        undo={
          pending && id ? (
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

  function day(date: string) {
    if (!today) return null;
    const tomorrow = date === addDays(today, 1);
    const away = awayWords(date);
    const items = rows.items[date]!;
    const waitingTasks = new Set(items.filter((item) => item.pending).map((item) => item.entry.task_id));
    return (
      <section key={date} className={styles.group} aria-labelledby={`${headingId(date)} ${subId(date)}`}>
        <div className={[styles.head, tomorrow && styles.soon].filter(Boolean).join(" ")}>
          <span className={styles.tile} aria-hidden="true">
            <span className={styles.dow}>{format.weekdayShort(date)}</span>
            <span className={styles.num}>{dayOfMonth(date)}</span>
          </span>
          <span>
            {/* Named by its date too: "Saturday" alone would not tell two Saturdays apart, when jumped to or listed. */}
            <Heading look="h3" as="h2" id={headingId(date)} aria-labelledby={`${headingId(date)} ${subId(date)}`} className={styles.title} tabIndex={-1}>
              {tomorrow ? t("screens.upcoming.tomorrow") : format.weekdayOfDay(date)}
            </Heading>
            <Label id={subId(date)} className={styles.sub}>
              {tomorrow || !away ? format.weekdayDayMonth(date, today) : t("screens.upcoming.dayAway", { date: format.dayMonth(date, today), away })}
            </Label>
          </span>
        </div>
        <ul className={styles.list}>{items.map((item) => row(date, item, waitingTasks))}</ul>
      </section>
    );
  }

  function jump(date: string) {
    const heading = document.getElementById(headingId(date));
    if (!heading) return;
    (heading.closest("section") ?? heading).scrollIntoView?.({ block: "start", behavior: reducedMotion() ? "auto" : "smooth" });
    heading.focus({ preventScroll: true });
  }

  const tryAgain = (
    <Button size="sm" onClick={() => void retry(async () => void (await upcoming.refetch()))}>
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
          : null;

  return (
    <>
      <PageHead
        eyebrow={data ? t("screens.upcoming.eyebrow", { date: format.longDay(data.from) }) : undefined}
        title={t("screens.upcoming.title")}
        sub={t("screens.upcoming.sub")}
      />
      <div ref={area}>
        {region}
        <div className={styles.notes} role="status" aria-live="polite">{noteText ? <p className={styles.note}>{noteText}</p> : null}</div>

        {upcoming.isPending ? <p className={styles.hint}>{t("screens.upcoming.loading")}</p> : null}
        {upcoming.isError && !data ? <EmptyState title={readMessage ?? t("screens.upcoming.loadFailed")} action={tryAgain} /> : null}
        {/* A refresh the server refused (while the list is being brought up to date): the list stays, and the reason is said. */}
        {upcoming.isError && data ? (
          <div className={styles.note} role="status">
            <p>{readMessage ?? t("screens.upcoming.loadFailed")}</p>
            {tryAgain}
          </div>
        ) : null}

        {data && today ? (
          <div className={styles.upc}>
            <aside className={styles.aside}>
              <UpcomingCalendar today={today} to={data.to} planned={new Set(dates)} onJump={jump} />
            </aside>
            <div className={styles.listArea}>
              {dates.length ? (
                <>
                  {dates.map(day)}
                  <p className={styles.end}>
                    <Label>{t("screens.upcoming.end", { date: format.dayMonth(data.to, today) })}</Label>
                  </p>
                </>
              ) : (
                <EmptyState page title={t("screens.upcoming.emptyTitle")} iconPath={calendarPath}>
                  {t("screens.upcoming.emptyText")}
                </EmptyState>
              )}
            </div>
          </div>
        ) : null}
      </div>
    </>
  );
}
