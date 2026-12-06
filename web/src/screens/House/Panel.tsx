import type { ReactNode } from "react";
import { Heading } from "../../components/Type/Type";
import styles from "./Panel.module.css";

/**
 * A panel of the House screen: a numbered head over a surface. The number is counted by the page (see `.house` in
 * HouseScreen.module.css), so a panel added between two others renumbers the rest without anyone editing them.
 */
export function Panel({ id, title, children }: { id: string; title: string; children: ReactNode }) {
  return (
    <section className={styles.panel} aria-labelledby={id}>
      <div className={styles.head}>
        <span className={styles.no} aria-hidden="true" />
        <Heading look="h3" as="h2" id={id}>
          {title}
        </Heading>
      </div>
      {children}
    </section>
  );
}
