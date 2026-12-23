import type { ReactNode } from "react";
import { useTranslation } from "react-i18next";
import { ButtonLink, ButtonPlus } from "../components/Button/Button";
import { Heading, Label } from "../components/Type/Type";
import { useEditorLinkState } from "../tasks/backTarget";
import styles from "./PageHead.module.css";

export type PageHeadProps = {
  eyebrow?: string;
  title: string;
  sub?: ReactNode;
  /** Show the "Add task" key (computer only; the phone has it in the bottom bar). */
  showAdd?: boolean;
  /** A key of the screen's own, in the place of "Add task" (computer only). */
  action?: { to: string; label: string };
  /** "mega" for the four main screens; "h1" (plain page title) for the editor and other inner screens. */
  look?: "mega" | "h1";
};

/** The mega page title with its small label, line of explanation and, on the computer, Add task. */
export function PageHead({ eyebrow, title, sub, showAdd = true, look = "mega", action }: PageHeadProps) {
  const { t } = useTranslation();
  const editorLink = useEditorLinkState();
  return (
    <div className={styles.head}>
      <div className={styles.titles}>
        {eyebrow ? (
          <Label as="p" tint="yellow" className={styles.eyebrow}>
            {eyebrow}
          </Label>
        ) : null}
        <Heading look={look}>{title}</Heading>
        {sub ? <p className={styles.sub}>{sub}</p> : null}
      </div>
      {action ? (
        <ButtonLink to={action.to} variant="primary" size="lg" className={styles.add}>
          <ButtonPlus /> {action.label}
        </ButtonLink>
      ) : showAdd ? (
        <ButtonLink to="/tasks/new" state={editorLink} variant="primary" size="lg" className={styles.add}>
          <ButtonPlus /> {t("shell.addTask")}
        </ButtonLink>
      ) : null}
    </div>
  );
}
