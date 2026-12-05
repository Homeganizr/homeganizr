import { ButtonLink, ButtonPlus } from "../components/Button/Button";
import { Heading, Label } from "../components/Type/Type";
import styles from "./PageHead.module.css";

export type PageHeadProps = {
  eyebrow?: string;
  title: string;
  sub?: string;
  /** Show the "Add task" key (computer only; the phone has it in the bottom bar). */
  showAdd?: boolean;
};

/** The mega page title with its small label, line of explanation and, on the computer, Add task. */
export function PageHead({ eyebrow, title, sub, showAdd = true }: PageHeadProps) {
  return (
    <div className={styles.head}>
      <div>
        {eyebrow ? (
          <Label as="p" tint="yellow" className={styles.eyebrow}>
            {eyebrow}
          </Label>
        ) : null}
        <Heading look="mega">{title}</Heading>
        {sub ? <p className={styles.sub}>{sub}</p> : null}
      </div>
      {showAdd ? (
        <ButtonLink to="/tasks/new" variant="primary" size="lg" className={styles.add}>
          <ButtonPlus /> Add task
        </ButtonLink>
      ) : null}
    </div>
  );
}
