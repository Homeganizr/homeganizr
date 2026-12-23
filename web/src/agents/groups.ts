import { useTranslation } from "react-i18next";
import { agentToolGroups, type AgentTool, type AgentToolGroup } from "./queries";

/** The four group headings, in the member's language. The keys are written out so the catalogue check sees each used. */
export function useGroupNames(): Record<AgentToolGroup, string> {
  const { t } = useTranslation();
  return {
    reading: t("agents.groups.reading"),
    tasks: t("agents.groups.tasks"),
    things: t("agents.groups.things"),
    you: t("agents.groups.you"),
  };
}

/** The catalogue split into its groups, in the screen's order; a group with no tool is left out. */
export function groupTools(tools: readonly AgentTool[]): { group: AgentToolGroup; tools: AgentTool[] }[] {
  return agentToolGroups
    .map((group) => ({ group, tools: tools.filter((tool) => tool.group === group) }))
    .filter((entry) => entry.tools.length > 0);
}
