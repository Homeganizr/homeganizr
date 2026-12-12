import { useId } from "react";
import { useTranslation } from "react-i18next";
import { useAgentSettings, useAgentTokens } from "../../agents/queries";
import { AgentTokens } from "./AgentTokens";
import { NewTokenForm } from "./NewTokenForm";
import { Panel } from "./Panel";
import { useAnnouncer } from "./useAnnouncer";
import styles from "./HouseScreen.module.css";

/**
 * The Agents panel: a line that says where the household's limits are, the member's own
 * tokens, and "New token". Each part follows its live message and keeps what is typed when a list changes.
 */
export function AgentsPanel() {
  const { t } = useTranslation();
  const headingId = useId();
  const settings = useAgentSettings();
  const tokens = useAgentTokens();
  const { say, region } = useAnnouncer();
  return (
    <Panel id={headingId} title={t("agents.title")}>
      <p className={styles.note}>{t("agents.hint")}</p>
      <p className={styles.note}>{t("agents.limitsIn")}</p>
      {settings.data?.enabled === false ? <p className={styles.note}>{t("agents.limits.offLine")}</p> : null}
      <AgentTokens tokens={tokens} say={say} />
      <NewTokenForm settings={settings.data} say={say} />
      {region}
    </Panel>
  );
}
