import type { ReactNode } from "react";
import styles from "./EmptyState.module.css";

export type EmptyStateProps = {
  title: string;
  children?: ReactNode;
  /** Optional icon: SVG path data on a 16 by 16 grid. */
  iconPath?: string;
  /** The path cuts its own holes (the drawn icons of the shell that say so). */
  iconEvenOdd?: boolean;
  /** A way back, for example a "Show everything" key. */
  action?: ReactNode;
  /** A whole-page empty state on the card surface. */
  page?: boolean;
  as?: "div" | "li";
};

/** Neutral and warm. It says what is not there and offers a way back; it never congratulates or counts. */
export function EmptyState({ title, children, iconPath, iconEvenOdd, action, page, as: Tag = "div" }: EmptyStateProps) {
  return (
    <Tag className={[styles.empty, page && styles.page].filter(Boolean).join(" ")}>
      {iconPath ? (
        <svg className={styles.icon} viewBox="0 0 16 16" aria-hidden="true">
          <path d={iconPath} fillRule={iconEvenOdd ? "evenodd" : undefined} />
        </svg>
      ) : null}
      <span className={styles.title}>{title}</span>
      {children ? <p className={styles.text}>{children}</p> : null}
      {action ? <div className={styles.action}>{action}</div> : null}
    </Tag>
  );
}
