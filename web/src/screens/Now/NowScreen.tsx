import { useEffect, useId, useState } from "react";
import { useTranslation } from "react-i18next";
import { useLocation, useNavigate } from "react-router";
import { Button } from "../../components/Button/Button";
import { Chip } from "../../components/Chip/Chip";
import { EmptyState } from "../../components/EmptyState/EmptyState";
import { SectionHeader } from "../../components/SectionHeader/SectionHeader";
import { TaskCard } from "../../components/TaskCard/TaskCard";
import { UndoRow } from "../../components/UndoRow/UndoRow";
import { useFormat } from "../../i18n/format";
import { PageHead } from "../../shell/PageHead";
import { savedFor } from "../../tasks/backTarget";
import { useNow, type NowEntry, type NowSection } from "../../tasks/queries";
import { useAnnouncer } from "../House/useAnnouncer";
import { useUndoWindow, type Item, type Note } from "./useUndoWindow";
import styles from "./NowScreen.module.css";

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
  const { say, clear, region } = useAnnouncer();
  const [note, setNote] = useState<Note | { kind: "savedLater"; date: string } | null>(null);
  const todayId = useId();
  const openId = useId();
  const anyId = useId();

  const rows = useUndoWindow(now.data, {
    onActed: (kind, title) => say(kind === "done" ? t("screens.now.doneAnnounce", { title }) : t("screens.now.discardedAnnounce", { title })),
    onBack: (title) => say(t("screens.now.backAnnounce", { title })),
    onLeft: clear,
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
  const today = now.data?.today;

  function metaOf(section: NowSection, entry: NowEntry) {
    if (section === "still_open" && entry.date) return t("screens.now.metaSince", { date: format.shortDay(entry.date) });
    if (section === "any_time") {
      return entry.date ? t("screens.now.metaBy", { date: format.shortDay(entry.date) }) : t("screens.now.metaWhenever");
    }
    return t("screens.now.metaToday");
  }

  function row(section: NowSection, { entry, pending }: Item, index: number) {
    const id = entry.occurrence_id;
    return (
      <TaskCard
        key={id}
        rowId={id}
        title={entry.title}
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
        // A pressed check only completes: taking a completion back is the Undo key's job.
        onCheckedChange={(checked) => {
          if (checked && !pending) rows.complete(entry, section, index);
        }}
        onDiscard={pending ? undefined : () => rows.discard(entry, section, index)}
        undo={
          pending ? (
            <UndoRow
              kind={pending.kind}
              name={pending.kind === "done" ? t("undo.nameDone", { title: entry.title }) : t("undo.nameDiscarded", { title: entry.title })}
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
            items.map((item, index) => row(name, item, index))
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
      {region}
      <div className={styles.notes} role="status" aria-live="polite">{noteText ? <p className={styles.note}>{noteText}</p> : null}</div>

      {now.isPending ? <p className={styles.hint}>{t("screens.now.loading")}</p> : null}
      {now.isError && !now.data ? (
        <EmptyState
          title={t("screens.now.loadFailed")}
          action={
            <Button size="sm" onClick={() => void now.refetch()}>
              {t("screens.now.retry")}
            </Button>
          }
        />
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
    </>
  );
}
