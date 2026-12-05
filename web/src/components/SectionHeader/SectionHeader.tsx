import { Heading, Label } from "../Type/Type";
import styles from "./SectionHeader.module.css";

export type SectionHeaderProps = {
  id?: string;
  title: string;
  /** Small pixel note on the right, for example "Wednesday". */
  note?: string;
  /** Heading level to render; the look is always the section style. */
  as?: "h2" | "h3";
};

/** A cyan Bungee heading over a rule, with an optional small note on the right. */
export function SectionHeader({ id, title, note, as = "h2" }: SectionHeaderProps) {
  return (
    <div className={styles.head}>
      <Heading look="h2" as={as} tint="cyan" id={id}>
        {title}
      </Heading>
      {note ? <Label className={styles.note}>{note}</Label> : null}
    </div>
  );
}
