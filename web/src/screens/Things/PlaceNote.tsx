import { useTranslation } from "react-i18next";
import styles from "./Things.module.css";

export type NameProblem =
  "invalid_name" | "place_name_taken" | "too_many_places" | "place_too_deep" | "parent_not_found" | "failed";

/** The plain note under a name field. The wrapper is always in the page, so a reader is listening when it fills. */
export function PlaceNote({ id, problem, parent }: { id: string; problem: NameProblem | null; parent: string }) {
  const { t } = useTranslation();
  const text: Record<NameProblem, string> = {
    invalid_name: t("places.noteInvalid"),
    place_name_taken: t("places.noteTaken", { parent }),
    too_many_places: t("places.noteTooMany"),
    place_too_deep: t("places.noteTooDeep"),
    parent_not_found: t("places.noteParentGone"),
    failed: t("places.noteFailed"),
  };
  return (
    <div role="status" aria-live="polite">
      {problem ? (
        <p id={id} className={styles.note}>
          {text[problem]}
        </p>
      ) : null}
    </div>
  );
}
