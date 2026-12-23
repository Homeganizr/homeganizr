import { useEffect, useRef } from "react";
import { useTranslation } from "react-i18next";
import type { CountProblem, useCounting } from "../../items/counting";
import styles from "./Items.module.css";

/** Says that a count was refused or may not have been saved. */
export function CountNote({ counting }: { counting: ReturnType<typeof useCounting> }) {
  const { t } = useTranslation();

  // A note about a count is for whoever saw it: leaving drops it.
  const dismiss = useRef(counting.dismissProblem);
  useEffect(() => {
    dismiss.current = counting.dismissProblem;
  });
  const seen = useRef(false);
  const saw = useRef(counting.sawProblem);
  useEffect(() => {
    saw.current = counting.sawProblem;
  });
  const note = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (!counting.problem) return;
    // Below a long list it would be off screen, and it counts as seen.
    note.current?.scrollIntoView?.({ block: "nearest" });
    seen.current = true;
    saw.current();
  }, [counting.problem]);
  useEffect(
    () => () => {
      if (seen.current) dismiss.current();
    },
    [],
  );

  function sentence(problem: CountProblem) {
    const name = problem.name;
    const texts = {
      range: t("items.countRange", { name }),
      none: t("items.countNone", { name }),
      gone: t("items.countGone", { name }),
      failed: t("items.countFailed", { name }),
    };
    return texts[problem.reason];
  }

  return (
    <div role="status" aria-live="polite">
      {counting.problem ? (
        <p ref={note} className={styles.note}>
          {sentence(counting.problem)}
        </p>
      ) : null}
    </div>
  );
}
