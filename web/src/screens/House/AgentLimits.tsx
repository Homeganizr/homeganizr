import { useId, useRef, useState } from "react";
import type { UseQueryResult } from "@tanstack/react-query";
import { useTranslation } from "react-i18next";
import { groupTools, useGroupNames } from "../../agents/groups";
import { agentRefusalOf, useSaveAgentSettings, type AgentSettings } from "../../agents/queries";
import { useToolLabel } from "../../agents/toolLabels";
import { Button } from "../../components/Button/Button";
import { Toggle } from "../../components/Toggle/Toggle";
import { Label } from "../../components/Type/Type";
import { useFormat } from "../../i18n/format";
import { AgentNote } from "./AgentNote";
import styles from "./AgentsPanel.module.css";
import members from "./MembersPanel.module.css";

type Wanted = { enabled?: boolean; disabled_tools?: string[] };

/** "Try again" for something that could not be read: one press, one read. */
export function RetryKey({ retry, label }: { retry: () => Promise<unknown>; label: string }) {
  const busy = useRef(false);
  const [waiting, setWaiting] = useState(false);
  return (
    <Button
      size="sm"
      aria-disabled={waiting || undefined}
      onClick={() => {
        if (busy.current) return;
        busy.current = true;
        setWaiting(true);
        void retry().finally(() => {
          busy.current = false;
          setWaiting(false);
        });
      }}
    >
      {label}
    </Button>
  );
}

/**
 * The household's limits. The owner has the switches; everyone else reads the same facts in plain words, with nothing
 * that looks like a control. Each switch saves at once and is announced; a refused save puts the switch back and says
 * why in the note. One save at a time: while one is on its way every switch is busy (still focusable, does nothing).
 */
export function AgentLimits({
  settings,
  owner,
  say,
}: {
  settings: UseQueryResult<AgentSettings>;
  owner: boolean;
  say: (text: string) => void;
}) {
  const { t } = useTranslation();
  const format = useFormat();
  const toolLabel = useToolLabel();
  const groupNames = useGroupNames();
  const save = useSaveAgentSettings();
  const saving = useRef(false);
  const [wanted, setWanted] = useState<Wanted | null>(null);
  const [problem, setProblem] = useState<string | null>(null);
  const [open, setOpen] = useState(false);
  const listId = useId();
  const noteId = useId();
  const data = settings.data;

  if (!data) {
    const failed = settings.isError;
    return (
      <div className={styles.section + " " + styles.first}>
        <Label as="h3" tint="yellow">
          {t("agents.limits.title")}
        </Label>
        {failed ? (
          <>
            <p className={styles.lead}>{t("agents.limits.loadFailed")}</p>
            <div className={styles.keyRow}>
              <RetryKey retry={settings.refetch} label={t("agents.limits.retry")} />
            </div>
          </>
        ) : (
          <p className={styles.lead}>{t("agents.limits.loading")}</p>
        )}
      </div>
    );
  }

  const enabled = wanted?.enabled ?? data.enabled;
  const disabled = new Set(wanted?.disabled_tools ?? data.disabled_tools);
  const groups = groupTools(data.tools);
  const order = new Map(data.tools.map((tool, index) => [tool.name, index]));

  function change(next: Wanted, said: string) {
    if (saving.current) return;
    saving.current = true;
    setWanted(next);
    setProblem(null);
    void (async () => {
      try {
        await save(next);
        say(said);
      } catch (error) {
        const { message } = agentRefusalOf(error);
        setProblem(message || t("agents.limits.noteFailed"));
      } finally {
        saving.current = false;
        setWanted(null); // the answer is laid in the entry; a refusal leaves the server's value, which puts the switch back
      }
    })();
  }

  function toggleTool(name: string, allowed: boolean) {
    const next = new Set(disabled);
    if (allowed) next.delete(name);
    else next.add(name);
    const list = [...next].sort((a, b) => (order.get(a) ?? Infinity) - (order.get(b) ?? Infinity));
    const tool = toolLabel(name);
    change({ disabled_tools: list }, allowed ? t("agents.limits.toolOn", { tool }) : t("agents.limits.toolOff", { tool }));
  }

  const switchedOff = data.tools.filter((tool) => disabled.has(tool.name)).map((tool) => toolLabel(tool.name));
  const busy = wanted !== null || undefined;

  return (
    <div className={styles.section + " " + styles.first}>
      <Label as="h3" tint="yellow">
        {t("agents.limits.title")}
      </Label>

      {owner ? (
        <Toggle
          label={t("agents.limits.masterSwitch")}
          checked={enabled}
          aria-disabled={busy}
          aria-describedby={problem ? noteId : undefined}
          onChange={(event) =>
            change({ enabled: event.target.checked }, event.target.checked ? t("agents.limits.announceOn") : t("agents.limits.announceOff"))
          }
        />
      ) : (
        <p className={styles.lead}>{enabled ? t("agents.limits.onLine") : t("agents.limits.offLine")}</p>
      )}
      {owner && !enabled ? <p className={styles.lead}>{t("agents.limits.offLine")}</p> : null}
      {!owner ? (
        <p className={styles.lead}>
          {switchedOff.length === 0 ? t("agents.limits.allAllowed") : t("agents.limits.someOff", { tools: format.list(switchedOff) })}{" "}
          {t("agents.limits.ownerOnly")}
        </p>
      ) : null}

      <div className={styles.keyRow}>
        <Button size="sm" aria-expanded={open} aria-controls={listId} onClick={() => setOpen((was) => !was)}>
          {owner ? t("agents.limits.chooseTools") : t("agents.limits.seeTools")}
        </Button>
      </div>

      {open ? (
        <div id={listId} className={styles.groups}>
          {groups.map(({ group, tools }) =>
            owner ? (
              <fieldset key={group} className={styles.group}>
                <legend>
                  <Label tint="yellow">{groupNames[group]}</Label>
                </legend>
                <ul className={styles.tools}>
                  {tools.map((tool) => (
                    <li key={tool.name}>
                      <Toggle
                        label={toolLabel(tool.name)}
                        checked={!disabled.has(tool.name)}
                        aria-disabled={busy}
                        aria-describedby={problem ? noteId : undefined}
                        onChange={(event) => toggleTool(tool.name, event.target.checked)}
                      />
                    </li>
                  ))}
                </ul>
              </fieldset>
            ) : (
              <div key={group} className={styles.group}>
                <Label as="h4" tint="yellow">
                  {groupNames[group]}
                </Label>
                <ul className={styles.tools}>
                  {tools.map((tool) => (
                    <li key={tool.name} className={styles.tool}>
                      <span className={styles.toolName}>{toolLabel(tool.name)}</span>
                      <span className={`${members.tag} ${disabled.has(tool.name) ? members.dim : ""} ${styles.tag}`}>
                        {disabled.has(tool.name) ? t("agents.limits.offTag") : t("agents.limits.allowedTag")}
                      </span>
                    </li>
                  ))}
                </ul>
              </div>
            ),
          )}
        </div>
      ) : null}

      <AgentNote id={noteId} text={problem} />
    </div>
  );
}
