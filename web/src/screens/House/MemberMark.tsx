import type { HouseholdMember } from "../../members/queries";
import styles from "./MembersPanel.module.css";

/**
 * A member's colour marker with their initial. Decoration: the name beside it is what a reader gets. A person who has
 * not joined yet has no colour: their marker is an empty outline.
 */
export function MemberMark({ name, colour }: { name: string; colour?: HouseholdMember["colour"] }) {
  return (
    <span className={`${styles.mark} ${colour ? styles[colour] : styles.neutral}`} aria-hidden="true">
      {[...name.trim()][0]?.toUpperCase() ?? ""}
    </span>
  );
}
