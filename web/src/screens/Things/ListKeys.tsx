import type { Ref } from "react";
import { useTranslation } from "react-i18next";
import { ButtonLink } from "../../components/Button/Button";
import styles from "./Lists.module.css";

export type ListTab = "expiring" | "low";

const paths: Record<ListTab, string> = { expiring: "/things/lists", low: "/things/lists?tab=low" };

/** The two keys to the lists, on Things and, as tabs, on the lists' own page. */
export function ListKeys({ current, currentRef }: { current?: ListTab; currentRef?: Ref<HTMLAnchorElement> }) {
  const { t } = useTranslation();
  const keys = [
    { tab: "expiring" as const, label: t("lists.expiring") },
    { tab: "low" as const, label: t("lists.low") },
  ];
  return (
    <nav className={styles.keys} aria-label={t("lists.label")}>
      {keys.map(({ tab, label }) => (
        <ButtonLink
          key={tab}
          ref={current === tab ? currentRef : undefined}
          to={paths[tab]}
          variant="secondary"
          className={styles.key}
          aria-current={current === tab ? "page" : undefined}
        >
          {label}
        </ButtonLink>
      ))}
    </nav>
  );
}
