import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { useTranslation } from "react-i18next";
import { useNavigate } from "react-router";
import { ServerMessage } from "../../api/serverMessage";
import { Button, ButtonLink } from "../../components/Button/Button";
import { Chip } from "../../components/Chip/Chip";
import { SchedulePlain } from "../../components/SchedulePlain/SchedulePlain";
import { OptionCards } from "../../components/OptionCards/OptionCards";
import { SegmentedControl } from "../../components/SegmentedControl/SegmentedControl";
import { Select } from "../../components/Select/Select";
import { TextInput } from "../../components/TextInput/TextInput";
import { Toggle } from "../../components/Toggle/Toggle";
import { Label } from "../../components/Type/Type";
import { useSingleShot } from "../../lib/useSingleShot";
import type { HouseholdMember } from "../../members/queries";
import type { Room } from "../../rooms/queries";
import { refusalOf, useSaveTask } from "../../tasks/queries";
import {
  everyMax,
  everyMin,
  inputOf,
  isEvery,
  laterDayOf,
  problemOf,
  refusedFieldOf,
  scheduleOf,
  type DateMode,
  type Draft,
  type IntervalUnit,
  type Kind,
} from "../../tasks/taskDraft";
import { Panel } from "../House/Panel";
import { EditorNote } from "./EditorNote";
import styles from "./EditorScreen.module.css";

type Field = "title" | "notes" | "date" | "every" | "firstDue" | "end" | "person" | "room" | "save";
type Problems = Partial<Record<Field, string>>;

export type EditorFormProps = {
  /** The task being edited; none for a new one. */
  taskId: string | undefined;
  /** What the form starts with. Taken once: nothing read later (a refetch, a live message) replaces what is typed. */
  initial: Draft;
  members: HouseholdMember[];
  rooms: Room[];
  /** The household's day. */
  today: string;
  /** Where Cancel goes, and where a save returns to (Now instead, for a task saved for a later day). */
  from: string;
};

/**
 * The editor of a task, one-off or repeating after completion: what, when, who and where. Its fields belong to the form until it is saved. One press, one
 * request: Enter twice, or Enter then a click, sends one save.
 */
export function EditorForm({ taskId, initial, members, rooms, today, from }: EditorFormProps) {
  const { t } = useTranslation();
  const navigate = useNavigate();
  const save = useSaveTask(taskId);
  const once = useSingleShot();
  const form = useRef<HTMLFormElement>(null);
  const [typed, setDraft] = useState(initial);
  const [problems, setProblems] = useState<Problems>({});
  const [saving, setSaving] = useState(false);
  const ids = {
    title: useId(),
    notes: useId(),
    date: useId(),
    every: useId(),
    firstDue: useId(),
    end: useId(),
    person: useId(),
    room: useId(),
    save: useId(),
    roomField: useId(),
  };
  // While a save is on its way the form is busy: the request carries what is on screen, and nothing typed is lost.
  const savingNow = useRef(false);
  const change = (patch: Partial<Draft>) => {
    if (savingNow.current) return;
    setDraft((was) => ({ ...was, ...patch }));
    // A note belongs to what was typed: changing the field it sits on takes it away. The first due date and the end date
    // are read together by the server, so a note on one goes when either changes.
    const gone = new Set<Field>();
    if ("title" in patch) gone.add("title");
    if ("notes" in patch) gone.add("notes");
    if ("date" in patch || "mode" in patch) gone.add("date");
    if ("every" in patch || "unit" in patch) gone.add("every");
    if ("firstDue" in patch || "endDate" in patch) (["firstDue", "end"] as const).forEach((field) => gone.add(field));
    if ("assigneeId" in patch) gone.add("person");
    if ("roomId" in patch) gone.add("room");
    if (gone.size > 0) setProblems((was) => (Object.keys(was).some((field) => gone.has(field as Field)) ? Object.fromEntries(Object.entries(was).filter(([field]) => !gone.has(field as Field))) : was));
  };
  // The answer belongs to this editor: once the member has left it, the answer moves nobody and fills nothing.
  const mounted = useRef(true);
  useEffect(() => {
    mounted.current = true;
    return () => void (mounted.current = false);
  }, []);
  // A person or a room removed elsewhere while the form is open falls back, visibly, to Nobody or No room, and that is
  // what is saved.
  const draft: Draft = {
    ...typed,
    assigneeId: members.some((member) => member.id === typed.assigneeId) ? typed.assigneeId : "",
    roomId: rooms.some((room) => room.id === typed.roomId) ? typed.roomId : "",
  };

  const focus = (field: Exclude<Field, "save">) => {
    const target = {
      title: () => document.getElementById(ids.title),
      notes: () => document.getElementById(ids.notes),
      date: () => document.getElementById(ids.date),
      every: () => document.getElementById(ids.every),
      firstDue: () => document.getElementById(ids.firstDue),
      end: () => document.getElementById(ids.end),
      person: () => form.current?.querySelector<HTMLElement>("input[name=person]:checked"),
      room: () => document.getElementById(ids.roomField),
    }[field]();
    target?.focus();
  };

  function submit(event: FormEvent) {
    event.preventDefault();
    void once(async () => {
      setProblems({});
      const body = inputOf(draft);
      if (draft.title.trim() === "") {
        setProblems({ title: t("screens.editor.noteTitle") });
        return focus("title");
      }
      const missing = problemOf(draft);
      if (!body || missing) {
        const field = missing ?? "date";
        setProblems({
          [field]:
            field === "every"
              ? t("screens.editor.noteEvery", { min: everyMin, max: everyMax })
              : field === "firstDue"
                ? t("screens.editor.noteFirstDue")
                : field === "end"
                  ? t("screens.editor.noteEnd")
                  : t("screens.editor.noteDate"),
        });
        return focus(field);
      }
      savingNow.current = true;
      setSaving(true);
      try {
        const saved = await save(body);
        if (!mounted.current) return;
        // A task on a later day is not on Now yet, and nothing else shows it: the editor goes to Now, which says so, once.
        const later = laterDayOf(saved.schedule, today);
        void navigate(later ? "/now" : from, { state: later ? { saved: { date: later } } : null });
      } catch (error) {
        if (!mounted.current) return;
        const refusal = refusalOf(error);
        const field: Field =
          refusal === "invalid_title" ? "title"
          : refusal === "invalid_notes" ? "notes"
          : refusal === "invalid_schedule" ? refusedFieldOf(draft, today)
          : refusal === "member_not_found" ? "person"
          : refusal === "room_not_found" ? "room"
          : "save";
        // The server's words when it gave them, for the refusals it makes on purpose; ours for anything else.
        const text = refusal !== "failed" && error instanceof ServerMessage ? error.message : t("screens.editor.noteFailed");
        setProblems({ [field]: text });
        if (field !== "save") focus(field);
      } finally {
        savingNow.current = false;
        if (mounted.current) setSaving(false);
      }
    });
  }

  const schedule = scheduleOf(draft);
  const person = members.find((member) => member.id === draft.assigneeId);
  const room = rooms.find((other) => other.id === draft.roomId);
  const dateLabel = draft.mode === "deadline" ? t("screens.editor.deadline") : t("screens.editor.scheduledDay");
  const noteIds = {
    title: `${ids.title}-note`,
    notes: `${ids.notes}-note`,
    date: `${ids.date}-note`,
    every: `${ids.every}-note`,
    firstDue: `${ids.firstDue}-note`,
    end: `${ids.end}-note`,
    person: `${ids.person}-note`,
    room: `${ids.room}-note`,
    save: `${ids.save}-note`,
  };
  /** What a field says about its note: marked invalid, and described by it, while there is one. */
  const aboutNote = (field: Field) => ({ "aria-invalid": problems[field] ? true : undefined, "aria-describedby": problems[field] ? noteIds[field] : undefined });
  const about = {
    title: aboutNote("title"),
    notes: aboutNote("notes"),
    date: aboutNote("date"),
    every: aboutNote("every"),
    firstDue: aboutNote("firstDue"),
    end: aboutNote("end"),
    room: aboutNote("room"),
  };
  /** What a field says while a save is on its way: read-only, and busy for a reader. */
  const busy = { readOnly: saving, "aria-disabled": saving || undefined };

  const modeOptions: { value: DateMode; label: string }[] = [
    { value: "scheduledDay", label: t("screens.editor.onDay") },
    { value: "deadline", label: t("screens.editor.byDeadline") },
    { value: "noDate", label: t("screens.editor.noDate") },
  ];
  const kindOptions: { value: Kind; title: string; text: string }[] = [
    { value: "oneOff", title: t("screens.editor.kindOneOff"), text: t("screens.editor.kindOneOffText") },
    { value: "afterCompletion", title: t("screens.editor.kindAfter"), text: t("screens.editor.kindAfterText") },
  ];
  // The unit's name agrees with the number where the language needs it ("1 month", "2 months"); an empty number reads as many.
  const count = isEvery(draft.every) ? Number(draft.every) : 2;
  const unitOptions: { value: IntervalUnit; label: string }[] = [
    { value: "days", label: t("screens.editor.unitDays", { count }) },
    { value: "weeks", label: t("screens.editor.unitWeeks", { count }) },
    { value: "months", label: t("screens.editor.unitMonths", { count }) },
    { value: "years", label: t("screens.editor.unitYears", { count }) },
  ];
  const personOptions = [{ value: "", label: t("chip.nobody") }, ...members.map((member) => ({ value: member.id, label: member.name }))];

  const whatId = useId();
  const whenId = useId();
  const whoId = useId();

  const facts = (
    <div className={styles.facts}>
      <div className={styles.fact}>
        <Label>{t("screens.editor.factPerson")}</Label>
        {person ? <Chip variant="person" name={person.name} color={person.colour} /> : <Chip variant="nobody" />}
      </div>
      <div className={styles.fact}>
        <Label>{t("screens.editor.factRoom")}</Label>
        {room ? <Chip variant="room" name={room.name} /> : <Chip variant="noRoom" />}
      </div>
    </div>
  );

  return (
    <form className={styles.editor} ref={form} onSubmit={submit} noValidate>
      <Panel id={whatId} title={t("screens.editor.whatPanel")}>
        <div className={styles.fields}>
          <div className={styles.field}>
            <TextInput
              id={ids.title}
              label={t("screens.editor.titleLabel")}
              look="title"
              value={draft.title}
              placeholder={t("screens.editor.titlePlaceholder")}
              autoComplete="off"
              {...busy}
              {...about.title}
              onChange={(event) => change({ title: event.target.value })}
            />
            <EditorNote id={noteIds.title} text={problems.title} />
          </div>
          <div className={styles.field}>
            <TextInput
              multiline
              id={ids.notes}
              label={t("screens.editor.notesLabel")}
              value={draft.notes}
              {...busy}
              {...about.notes}
              onChange={(event) => change({ notes: event.target.value })}
            />
            <EditorNote id={noteIds.notes} text={problems.notes} />
          </div>
        </div>
      </Panel>

      <Panel id={whenId} title={t("screens.editor.whenPanel")}>
        <div className={styles.fields}>
          <OptionCards
            legend={t("screens.editor.kindLegend")}
            name="schedule-kind"
            busy={saving}
            value={draft.kind}
            options={kindOptions}
            onChange={(kind) => change({ kind: kind as Kind })}
          />
          {draft.kind === "oneOff" ? (
            <div className={styles.sub}>
              <div className={styles.field}>
                <span className={styles.fieldLabel} aria-hidden="true">
                  {t("screens.editor.dateChoice")}
                </span>
                <SegmentedControl
                  hideLegend
                  legend={t("screens.editor.dateChoice")}
                  name="date-mode"
                  busy={saving}
                  value={draft.mode}
                  options={modeOptions}
                  onChange={(mode) => change({ mode: mode as DateMode })}
                />
              </div>
              {draft.mode === "noDate" ? null : (
                <div className={styles.field}>
                  <TextInput
                    id={ids.date}
                    type="date"
                    look="date"
                    label={dateLabel}
                    value={draft.date}
                    {...busy}
                    {...about.date}
                    onChange={(event) => change({ date: event.target.value })}
                  />
                  <EditorNote id={noteIds.date} text={problems.date} />
                </div>
              )}
            </div>
          ) : (
            <>
              <div className={styles.sub}>
                <div className={styles.field}>
                  <div className={styles.rule} role="group" aria-label={t("screens.editor.ruleLegend")}>
                    <span>{t("screens.editor.every")}</span>
                    <TextInput
                      id={ids.every}
                      type="number"
                      look="num"
                      hideLabel
                      label={t("screens.editor.everyLabel")}
                      min={everyMin}
                      max={everyMax}
                      value={draft.every}
                      {...busy}
                      {...about.every}
                      onChange={(event) => change({ every: event.target.value })}
                    />
                    <Select
                      aria-label={t("screens.editor.unitLabel")}
                      value={draft.unit}
                      aria-disabled={saving || undefined}
                      onChange={(event) => change({ unit: event.target.value as IntervalUnit })}
                    >
                      {unitOptions.map((option) => (
                        <option key={option.value} value={option.value}>
                          {option.label}
                        </option>
                      ))}
                    </Select>
                    <span>{t("screens.editor.afterDone")}</span>
                  </div>
                  <EditorNote id={noteIds.every} text={problems.every} />
                </div>
                <div className={styles.field}>
                  <TextInput
                    id={ids.firstDue}
                    type="date"
                    look="date"
                    label={t("screens.editor.firstDue")}
                    hint={t("screens.editor.firstDueHint")}
                    value={draft.firstDue}
                    {...busy}
                    {...about.firstDue}
                    onChange={(event) => change({ firstDue: event.target.value })}
                  />
                  <EditorNote id={noteIds.firstDue} text={problems.firstDue} />
                </div>
              </div>
              <div className={styles.sub}>
                <div className={styles.field}>
                  <div className={styles.rule}>
                    <Toggle
                      label={t("screens.editor.endsOnDate")}
                      checked={draft.hasEnd}
                      aria-disabled={saving || undefined}
                      onChange={(event) => {
                        // Switched off, the date is not part of the schedule any more: what was said about it goes.
                        if (!event.target.checked && !savingNow.current) setProblems((was) => ({ ...was, end: undefined }));
                        change({ hasEnd: event.target.checked });
                      }}
                    />
                    {draft.hasEnd ? (
                      <TextInput
                        id={ids.end}
                        type="date"
                        look="date"
                        hideLabel
                        label={t("screens.editor.endDate")}
                        value={draft.endDate}
                        {...busy}
                        {...about.end}
                        onChange={(event) => change({ endDate: event.target.value })}
                      />
                    ) : null}
                  </div>
                  <EditorNote id={noteIds.end} text={problems.end} />
                </div>
              </div>
            </>
          )}
        </div>
      </Panel>

      <Panel id={whoId} title={t("screens.editor.whoPanel")}>
        <div className={styles.cols}>
          <div className={styles.field}>
            <span className={styles.fieldLabel} aria-hidden="true">
              {t("screens.editor.person")}
            </span>
            <SegmentedControl
              hideLegend
              legend={t("screens.editor.person")}
              name="person"
              busy={saving}
              value={draft.assigneeId}
              options={personOptions}
              onChange={(assigneeId) => change({ assigneeId })}
            />
            <EditorNote id={noteIds.person} text={problems.person} />
          </div>
          <div className={styles.field}>
            <label className={styles.fieldLabel} htmlFor={ids.roomField}>
              {t("screens.editor.room")}
            </label>
            <Select
              block
              id={ids.roomField}
              value={draft.roomId}
              aria-disabled={saving || undefined}
              {...about.room}
              onChange={(event) => change({ roomId: event.target.value })}
            >
              <option value="">{t("chip.noRoom")}</option>
              {rooms.map((other) => (
                <option key={other.id} value={other.id}>
                  {other.name}
                </option>
              ))}
            </Select>
            <EditorNote id={noteIds.room} text={problems.room} />
          </div>
        </div>
      </Panel>

      <aside className={styles.side}>
        <div>
          {schedule ? (
            <SchedulePlain schedule={schedule} taskId={taskId}>
              {facts}
            </SchedulePlain>
          ) : (
            <p className={styles.hint}>
              {draft.kind === "oneOff" ? t("screens.editor.pickDay") : problemOf(draft) === "end" ? t("screens.editor.noteEnd") : t("screens.editor.pickRule")}
            </p>
          )}
        </div>
        <EditorNote id={noteIds.save} text={problems.save} />
        <div className={styles.actions}>
          <Button type="submit" variant="primary" size="lg" className={styles.saveKey} aria-disabled={saving || undefined}>
            {taskId ? t("screens.editor.saveKey") : t("screens.editor.addKey")}
          </Button>
          <ButtonLink to={from} variant="quiet" size="lg">
            {t("screens.editor.cancelKey")}
          </ButtonLink>
        </div>
      </aside>
    </form>
  );
}
