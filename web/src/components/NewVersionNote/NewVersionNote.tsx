import { useRef } from "react";
import { useTranslation } from "react-i18next";
import { Button } from "../Button/Button";
import styles from "./NewVersionNote.module.css";

/**
 * "A new version is ready." with a Refresh key. Calm information, not an alert: no dismiss, it stays until the page is
 * reloaded, and nothing reloads by itself, so nothing being typed is lost. One press, one reload: the guard is a ref,
 * set at once, because a second press can arrive before the page has gone.
 */
export function NewVersionNote({ onRefresh }: { onRefresh: () => void }) {
  const { t } = useTranslation();
  const pressed = useRef(false);
  return (
    <div className={styles.note}>
      <p className={styles.text}>{t("newVersion.text")}</p>
      <Button
        variant="secondary"
        size="sm"
        className={styles.button}
        onClick={() => {
          if (pressed.current) return;
          pressed.current = true;
          onRefresh();
        }}
      >
        {t("newVersion.refresh")}
      </Button>
    </div>
  );
}
