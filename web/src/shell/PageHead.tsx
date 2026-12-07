import { useTranslation } from "react-i18next";
import { useLocation } from "react-router";
import { ButtonLink, ButtonPlus } from "../components/Button/Button";
import { Heading, Label } from "../components/Type/Type";
import styles from "./PageHead.module.css";

export type PageHeadProps = {
  eyebrow?: string;
  title: string;
  sub?: string;
  /** Show the "Add task" key (computer only; the phone has it in the bottom bar). */
  showAdd?: boolean;
  /** "mega" for the four main screens; "h1" (plain page title) for the editor and other inner screens. */
  look?: "mega" | "h1";
};

/** The mega page title with its small label, line of explanation and, on the computer, Add task. */
export function PageHead({ eyebrow, title, sub, showAdd = true, look = "mega" }: PageHeadProps) {
  const { t } = useTranslation();
  const { pathname, search } = useLocation();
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
      {showAdd ? (
        <ButtonLink to="/tasks/new" state={{ from: pathname + search }} variant="primary" size="lg" className={styles.add}>
          <ButtonPlus /> {t("shell.addTask")}
        </ButtonLink>
      ) : null}
    </div>
  );
}
