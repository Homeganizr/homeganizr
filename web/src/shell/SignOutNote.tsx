import { useEffect, useRef } from "react";
import { useTranslation } from "react-i18next";
import { useSignOutFailure } from "../session/queries";
import styles from "./AppShell.module.css";

/**
 * Said when signing out did not work: the page does not change, so without a word the person could think they are
 * signed out. The region is always there, empty, so that the line is announced when it appears. The key that was
 * pressed can be far below it, so the line is brought into view.
 */
export function SignOutNote() {
  const { t } = useTranslation();
  const failure = useSignOutFailure();
  const note = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    note.current?.scrollIntoView?.({ block: "nearest" });
  }, [failure]);
  return (
    <div role="status">
      {failure ? (
        <p ref={note} className={styles.note}>
          {failure === "not_saved" ? t("shell.signOutCountNotSaved") : t("shell.signOutFailed")}
        </p>
      ) : null}
    </div>
  );
}
