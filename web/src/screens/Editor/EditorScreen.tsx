import { useLocation, useParams } from "react-router";
import { useTranslation } from "react-i18next";
import { ServerMessage } from "../../api/serverMessage";
import { Button, ButtonLink } from "../../components/Button/Button";
import { EmptyState } from "../../components/EmptyState/EmptyState";
import { useSingleShot } from "../../lib/useSingleShot";
import { useMembers } from "../../members/queries";
import { useRooms } from "../../rooms/queries";
import { PageHead } from "../../shell/PageHead";
import { backTarget } from "../../tasks/backTarget";
import { useNow, useTask } from "../../tasks/queries";
import { draftOf, newDraft } from "../../tasks/taskDraft";
import { EditorForm } from "./EditorForm";
import styles from "./EditorScreen.module.css";

/**
 * The task editor, for a one-off task: `/tasks/new` and `/tasks/:taskId`. The form is drawn once everything it offers is
 * known (the household's day, its members and rooms, and the task when editing), and starts from that. What is typed
 * after that is the form's own: no later read replaces it.
 */
export function EditorScreen() {
  const { t } = useTranslation();
  const { taskId } = useParams();
  const from = backTarget(useLocation().state);
  const now = useNow();
  const members = useMembers();
  const rooms = useRooms();
  const task = useTask(taskId);

  const gone = task.error instanceof ServerMessage && task.error.status === 404;
  const failed = !gone && (now.isError || members.isError || rooms.isError || task.isError);
  const ready = now.data && members.data && rooms.data && (taskId === undefined || task.data);
  // One press, one round of reads: a second press while they are on their way asks nothing more.
  const once = useSingleShot();
  const retry = () =>
    void once(async () => {
      await Promise.all([
        now.isError ? now.refetch() : null,
        members.isError ? members.refetch() : null,
        rooms.isError ? rooms.refetch() : null,
        task.isError ? task.refetch() : null,
      ]);
    });

  return (
    <>
      <div className={styles.back}>
        <ButtonLink to={from} variant="quiet" size="sm">
          <span aria-hidden="true">◄</span> {t("screens.editor.back")}
        </ButtonLink>
      </div>
      <PageHead
        eyebrow={taskId ? t("screens.editor.editTask") : t("screens.editor.newTitle")}
        title={taskId ? (task.data?.title ?? t("screens.editor.editTask")) : t("screens.editor.newTitle")}
        showAdd={false}
        look="h1"
      />
      {gone ? (
        <EmptyState
          page
          title={t("screens.editor.gone")}
          action={
            <ButtonLink to="/now" variant="primary" size="sm">
              {t("screens.editor.goneAction")}
            </ButtonLink>
          }
        />
      ) : failed && !ready ? (
        <EmptyState
          title={t("screens.editor.loadFailed")}
          action={
            <Button size="sm" onClick={retry}>
              {t("screens.editor.retry")}
            </Button>
          }
        />
      ) : ready ? (
        <EditorForm
          key={taskId ?? "new"}
          taskId={taskId}
          initial={task.data ? draftOf(task.data, now.data.today) : newDraft(now.data.today)}
          members={members.data}
          rooms={rooms.data}
          today={now.data.today}
          from={from}
        />
      ) : (
        <p className={styles.hint}>{t("screens.editor.loading")}</p>
      )}
    </>
  );
}
