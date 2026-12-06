import { useTranslation } from "react-i18next";
import styles from "./RoomsPanel.module.css";

export type NameProblem = "invalid_name" | "room_name_taken" | "too_many_rooms" | "failed";

/** The plain note under a name field. The wrapper is always in the page, so a reader is listening when it fills. */
export function RoomNote({ id, problem }: { id: string; problem: NameProblem | null }) {
  const { t } = useTranslation();
  return (
    <div role="status" aria-live="polite">
      {problem === "invalid_name" ? (
        <p id={id} className={styles.fieldNote}>
          {t("rooms.noteInvalid")}
        </p>
      ) : null}
      {problem === "room_name_taken" ? (
        <p id={id} className={styles.fieldNote}>
          {t("rooms.noteTaken")}
        </p>
      ) : null}
      {problem === "too_many_rooms" ? (
        <p id={id} className={styles.fieldNote}>
          {t("rooms.noteTooMany")}
        </p>
      ) : null}
      {problem === "failed" ? (
        <p id={id} className={styles.fieldNote}>
          {t("rooms.noteFailed")}
        </p>
      ) : null}
    </div>
  );
}
