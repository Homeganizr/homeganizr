import { useTranslation } from "react-i18next";
import { useSignOutFailed } from "../session/queries";
import styles from "./AppShell.module.css";

/**
 * Said when signing out did not work: the page does not change, so without a word the person could think they are
 * signed out. The region is always there, empty, so that the line is announced when it appears.
 */
export function SignOutNote() {
  const { t } = useTranslation();
  const failed = useSignOutFailed();
  return <div role="status">{failed ? <p className={styles.note}>{t("shell.signOutFailed")}</p> : null}</div>;
}
