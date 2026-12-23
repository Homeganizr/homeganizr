import { useEffect, useRef } from "react";
import { useTranslation } from "react-i18next";
import { Button } from "../components/Button/Button";
import { unsentReason } from "../pictures/notes";
import { useUnsent } from "../pictures/unsent";
import styles from "./AppShell.module.css";

/** Said wherever the member has gone: a picture they chose or removed did not go through. */
export function PictureNote() {
  const { t } = useTranslation();
  const { unsent, dismiss } = useUnsent();
  // The screen the member is on may be scrolled past the top, where the note is.
  const note = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (unsent) note.current?.scrollIntoView?.({ block: "nearest" });
  }, [unsent]);
  // The key goes with the note: the keyboard stays on the page.
  function close() {
    note.current?.closest("main")?.focus();
    dismiss();
  }
  return (
    <div role="status" aria-live="polite">
      {unsent ? (
        <div ref={note} className={styles.note}>
          <p>
            {unsent.what === "send"
              ? t("picture.unsent", { name: unsent.name })
              : t("picture.unremoved", { name: unsent.name })}
          </p>
          {unsent.what === "send" ? <p>{unsentReason(t, unsent.error)}</p> : null}
          <Button size="sm" onClick={close}>
            {t("picture.dismiss")}
          </Button>
        </div>
      ) : null}
    </div>
  );
}
