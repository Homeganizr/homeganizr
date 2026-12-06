import type { ReactNode } from "react";
import { useTranslation } from "react-i18next";
import { Link } from "react-router";
import { Button } from "../Button/Button";
import { Checkbox } from "../Checkbox/Checkbox";
import styles from "./TaskCard.module.css";

export type TaskCardStatus = "open" | "done" | "done-pending" | "discarded-pending";

export type TaskCardProps = {
  /** Plain text title; also names the complete and discard controls. */
  title: string;
  /** Where the title links to (the task editor). */
  href?: string;
  /** One plain line: when, and the schedule in words. */
  meta?: ReactNode;
  /** Chips for the person and the room. */
  chips?: ReactNode;
  status?: TaskCardStatus;
  checked?: boolean;
  onCheckedChange?: (checked: boolean) => void;
  /** Shows the Discard key when given. */
  onDiscard?: () => void;
  /** The undo row, shown in the pending states. */
  undo?: ReactNode;
  compact?: boolean;
};

/**
 * The shell of a task row: complete control, title, plain-language meta, chips and a quiet Discard key.
 * It holds no task logic; callers pass data and handlers. The date is stated in text and nothing changes colour.
 */
export function TaskCard({
  title,
  href,
  meta,
  chips,
  status = "open",
  checked,
  onCheckedChange,
  onDiscard,
  undo,
  compact,
}: TaskCardProps) {
  const { t } = useTranslation();
  const isDone = status === "done" || status === "done-pending";
  const cls = [
    styles.task,
    isDone && styles.done,
    (status === "done-pending" || status === "discarded-pending") && styles.pending,
    status === "discarded-pending" && styles.discarded,
    compact && styles.compact,
  ]
    .filter(Boolean)
    .join(" ");

  return (
    <li className={cls}>
      <span className={styles.check}>
        <Checkbox
          label={t("taskCard.doneLabel", { title })}
          checked={checked ?? isDone}
          onChange={(e) => onCheckedChange?.(e.target.checked)}
          readOnly={!onCheckedChange}
          tabIndex={status.endsWith("pending") ? -1 : undefined}
        />
      </span>
      <div>
        {href ? (
          <Link className={styles.title} to={href}>
            {title}
          </Link>
        ) : (
          <span className={styles.title}>{title}</span>
        )}
        {meta ? <p className={styles.meta}>{meta}</p> : null}
        {chips || onDiscard ? (
          <div className={styles.foot}>
            {chips ? <div className={styles.chips}>{chips}</div> : null}
            {onDiscard ? (
              <Button
                variant="discard"
                size="sm"
                className={styles.discard}
                aria-label={t("taskCard.discardLabel", { title })}
                onClick={onDiscard}
              >
                {t("taskCard.discard")}
              </Button>
            ) : null}
          </div>
        ) : null}
      </div>
      {status.endsWith("pending") ? undo : null}
    </li>
  );
}
