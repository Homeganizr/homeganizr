import { useId } from "react";
import { useTranslation } from "react-i18next";
import { useAgentSettings, useAgentTokens } from "../../agents/queries";
import { useMe } from "../../session/queries";
import { AgentLimits } from "./AgentLimits";
import { AgentTokens } from "./AgentTokens";
import { NewTokenForm } from "./NewTokenForm";
import { Panel } from "./Panel";
import { useAnnouncer } from "./useAnnouncer";
import styles from "./HouseScreen.module.css";

/**
 * The Agents panel: the household's limits (switches for the owner, plain words for everyone else), the member's own
 * tokens, and "New token". Each part follows its live message and keeps what is typed when a list changes.
 */
export function AgentsPanel() {
  const { t } = useTranslation();
  const headingId = useId();
  const owner = useMe().data?.member.owner === true;
  const settings = useAgentSettings();
  const tokens = useAgentTokens();
  const { say, region } = useAnnouncer();
  return (
    <Panel id={headingId} title={t("agents.title")}>
      <p className={styles.note}>{t("agents.hint")}</p>
      <AgentLimits settings={settings} owner={owner} say={say} />
      <AgentTokens tokens={tokens} say={say} />
      <NewTokenForm settings={settings.data} say={say} />
      {region}
    </Panel>
  );
}
