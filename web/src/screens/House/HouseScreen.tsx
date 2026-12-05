import { useId } from "react";
import { useTranslation } from "react-i18next";
import { SectionHeader } from "../../components/SectionHeader/SectionHeader";
import { LanguageControl } from "../../shell/LanguageControl";
import { Placeholder } from "../../shell/Placeholder";
import styles from "./HouseScreen.module.css";

/**
 * House: members and rooms (not built yet). It also holds the one thing a member sets for themselves today,
 * their language, until a profile or settings screen exists.
 */
export function HouseScreen() {
  const { t } = useTranslation();
  const headingId = useId();
  return (
    <Placeholder title={t("screens.house.title")} sub={t("screens.house.sub")} showAdd={false}>
      <section className={styles.language} aria-labelledby={headingId}>
        <SectionHeader id={headingId} title={t("language.title")} />
        <p className={styles.note}>{t("language.note")}</p>
        <LanguageControl />
      </section>
    </Placeholder>
  );
}
