import { useId } from "react";
import { Trans, useTranslation } from "react-i18next";
import { Button } from "../../components/Button/Button";
import { useMe, useSignOut } from "../../session/session";
import { SectionHeader } from "../../components/SectionHeader/SectionHeader";
import { LanguageControl } from "../../shell/LanguageControl";
import { Placeholder } from "../../shell/Placeholder";
import styles from "./HouseScreen.module.css";

/**
 * House: members and rooms (not built yet). It also holds the one thing a member sets for themselves today,
 * their language, until a profile or settings screen exists. It ends with who is signed in and Sign out, which is
 * how the phone signs out (the rail has the key on the computer).
 */
export function HouseScreen() {
  const { t } = useTranslation();
  const headingId = useId();
  const member = useMe().data?.member;
  const signOut = useSignOut();
  return (
    <Placeholder title={t("screens.house.title")} sub={t("screens.house.sub")} showAdd={false}>
      <section className={styles.language} aria-labelledby={headingId}>
        <SectionHeader id={headingId} title={t("language.title")} />
        <p className={styles.note}>{t("language.noteMember")}</p>
        <LanguageControl />
      </section>
      {member ? (
        <div className={styles.foot}>
          <span className={styles.signedIn}>
            <Trans i18nKey="screens.house.signedIn" values={{ name: member.name }} components={{ b: <b /> }} />
          </span>
          <Button
            size="sm"
            aria-disabled={signOut.isPending || undefined}
            onClick={() => {
              if (!signOut.isPending) signOut.mutate();
            }}
          >
            {t("shell.signOut")}
          </Button>
        </div>
      ) : null}
    </Placeholder>
  );
}
