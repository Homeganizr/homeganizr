import { useEffect, useRef, useState, type ReactNode } from "react";
import { Link } from "react-router";
import { Button, ButtonLink, ButtonPlus, type ButtonVariant } from "../../components/Button/Button";
import { Checkbox } from "../../components/Checkbox/Checkbox";
import { Chip } from "../../components/Chip/Chip";
import { Dialog, DialogSurface } from "../../components/Dialog/Dialog";
import { EmptyState } from "../../components/EmptyState/EmptyState";
import { SectionHeader } from "../../components/SectionHeader/SectionHeader";
import { FilterKeys, SegmentedControl } from "../../components/SegmentedControl/SegmentedControl";
import { Select } from "../../components/Select/Select";
import { TaskCard } from "../../components/TaskCard/TaskCard";
import { TextInput } from "../../components/TextInput/TextInput";
import { Toggle } from "../../components/Toggle/Toggle";
import { Heading, Label, Logo } from "../../components/Type/Type";
import { UndoRow } from "../../components/UndoRow/UndoRow";
import type { PreviewState } from "../../components/preview";
import { Health } from "../../Health";
import { Icon } from "../../shell/icons";
import navStyles from "../../shell/AppShell.module.css";
import styles from "./ComponentsPage.module.css";

const toc = [
  ["colour", "Colour"],
  ["type", "Type"],
  ["buttons", "Buttons"],
  ["check", "Complete control"],
  ["toggle", "Toggle"],
  ["seg", "Segmented"],
  ["fields", "Input and select"],
  ["chips", "Chips"],
  ["task", "Task row"],
  ["undo", "Undo window"],
  ["empty", "Empty state"],
  ["section", "Section header"],
  ["nav", "Navigation"],
  ["dialog", "Dialog"],
  ["server", "Server link"],
] as const;

type Variant = [label: string, state?: PreviewState, disabled?: boolean];
const states: Variant[] = [["Rest"], ["Hover", "hover"], ["Pressed", "pressed"], ["Focus", "focus"], ["Disabled", undefined, true]];

function Spec({ id, title, note, children }: { id: string; title: string; note: string; children: ReactNode }) {
  return (
    <section className={styles.spec} id={id} aria-labelledby={`${id}-h`}>
      <div className={styles.specHead}>
        <Heading look="h2" tint="cyan" id={`${id}-h`}>
          {title}
        </Heading>
        <p className={styles.specNote}>{note}</p>
      </div>
      {children}
    </section>
  );
}

function Sub({ children }: { children: ReactNode }) {
  return (
    <Label as="h3" className={styles.sub}>
      {children}
    </Label>
  );
}

function State({ label, children }: { label: string; children: ReactNode }) {
  return (
    <div className={styles.state}>
      <div className={styles.demo}>{children}</div>
      <Label>{label}</Label>
    </div>
  );
}

/** A colour role, with the value it resolves to right now. */
function Swatch({ token }: { token: string }) {
  const [value, setValue] = useState("");
  const chip = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (chip.current) setValue(getComputedStyle(chip.current).backgroundColor);
  }, []);
  return (
    <div className={styles.swatch}>
      <div ref={chip} className={styles.swatchChip} style={{ background: `var(--${token})` }} />
      <div className={styles.swatchText}>
        <span className={styles.swatchName}>{token}</span>
        <span className={styles.swatchValue}>{value}</span>
      </div>
    </div>
  );
}

function Swatches({ tokens }: { tokens: string[] }) {
  return (
    <div className={styles.swatches}>
      {tokens.map((t) => (
        <Swatch key={t} token={t} />
      ))}
    </div>
  );
}

function ButtonStates({ variant, children }: { variant: ButtonVariant; children: string }) {
  return (
    <div className={`${styles.specimen} ${styles.onPage} ${styles.states}`}>
      {states.map(([label, previewState, disabled]) => (
        <State key={label} label={label}>
          <Button variant={variant} previewState={previewState} disabled={disabled} tabIndex={previewState ? -1 : undefined}>
            {children}
          </Button>
        </State>
      ))}
    </div>
  );
}

export default function ComponentsPage() {
  const [who, setWho] = useState("all");
  const [days, setDays] = useState<string[]>(["mo", "th"]);
  const [room, setRoom] = useState("garage");
  const [open, setOpen] = useState(false);

  return (
    <div className={styles.doc}>
      <header className={styles.top}>
        <div>
          <Link to="/now" className={styles.logoLink} aria-label="Homeganizr, Now">
            <Logo />
          </Link>
          <Label as="p" tint="yellow" className={styles.sheetLabel}>
            Component sheet · direction arcade
          </Label>
        </div>
        <nav className={styles.links} aria-label="Screens">
          <ButtonLink to="/now" variant="quiet" size="sm">Now</ButtonLink>
          <ButtonLink to="/upcoming" variant="quiet" size="sm">Upcoming</ButtonLink>
          <ButtonLink to="/tasks" variant="quiet" size="sm">All tasks</ButtonLink>
          <ButtonLink to="/tasks/new" variant="quiet" size="sm">Editor</ButtonLink>
          <ButtonLink to="/house" variant="quiet" size="sm">House</ButtonLink>
          <ButtonLink to="/signin" variant="quiet" size="sm">Sign in</ButtonLink>
        </nav>
      </header>

      <nav className={styles.toc} aria-label="On this page">
        <Label>On this page</Label>
        {toc.map(([id, text]) => (
          <a key={id} href={`#${id}`}>
            {text}
          </a>
        ))}
      </nav>

      <main>
        <Spec
          id="colour"
          title="Colour"
          note="Indigo surfaces carry everything. Magenta is the one main action, cyan is state (selected, done, current), yellow is kept for focus and small labels. People carry a marker colour; cyan is never a person's colour. Shown here are the semantic variables and what they resolve to."
        >
          <Sub>Surfaces and lines</Sub>
          <Swatches tokens={["surface-well", "surface-page", "surface-card", "surface-key", "border-line", "border-key"]} />
          <Sub>Action, state and accents</Sub>
          <Swatches tokens={["action-face", "action-slab", "state-lit", "state-slab", "state-soft", "label-accent", "label-accent-slab"]} />
          <Sub>Member markers · people only, never state</Sub>
          <Swatches tokens={["member-magenta", "member-yellow", "member-lime", "member-violet", "member-sky"]} />
          <Sub>Text</Sub>
          <Swatches tokens={["text-strong", "text-dim", "text-faint", "text-off"]} />
        </Spec>

        <Spec id="type" title="Type" note="Bungee for headings and key labels, Atkinson Hyperlegible for everything you read, Silkscreen for small cabinet labels.">
          <div className={styles.typeRow}><Label>Mega · Bungee 44–72</Label><Heading look="mega" as="p">Now</Heading></div>
          <div className={styles.typeRow}><Label>H1 · Bungee 28–40</Label><Heading look="h1" as="p">Task editor</Heading></div>
          <div className={styles.typeRow}><Label>H2 · Bungee 20</Label><Heading look="h2" as="p" tint="cyan">Still open</Heading></div>
          <div className={styles.typeRow}><Label>H3 · Bungee 16</Label><Heading look="h3" as="p">If the day passes</Heading></div>
          <div className={styles.typeRow}><Label>Task title · Atkinson 17 bold</Label><p style={{ fontSize: "1.0625rem", fontWeight: 700 }}>Water the fiddle-leaf</p></div>
          <div className={styles.typeRow}><Label>Body · Atkinson 16</Label><p>The first Wednesday of the month, every 3 months. Old paint cans go to the depot, not the curb.</p></div>
          <div className={styles.typeRow}><Label>Small · Atkinson 14</Label><p style={{ fontSize: "var(--fs-small)", color: "var(--text-dim)" }}>Every month after it's done</p></div>
          <div className={styles.typeRow}><Label>Label · Silkscreen 12</Label><Label as="p">Wed 02 Dec 2026 · From earlier days</Label></div>
        </Spec>

        <Spec id="buttons" title="Buttons" note="Raised on a hard slab at rest. Pressing slides the face down onto the page and the slab disappears; release pops it back. Disabled sits flush and unlit. Press the “rest” ones.">
          <Sub>Primary</Sub>
          <ButtonStates variant="primary">Save task</ButtonStates>
          <Sub>Secondary</Sub>
          <ButtonStates variant="secondary">Edit task</ButtonStates>
          <Sub>Quiet</Sub>
          <ButtonStates variant="quiet">Cancel</ButtonStates>
          <Sub>Discard · never red, never loud</Sub>
          <ButtonStates variant="discard">Discard</ButtonStates>
          <Sub>Sizes</Sub>
          <div className={`${styles.specimen} ${styles.onPage} ${styles.row}`}>
            <Button variant="primary" size="lg"><ButtonPlus /> Add task</Button>
            <Button variant="secondary">Default</Button>
            <Button variant="quiet" size="sm">Small</Button>
          </div>
        </Spec>

        <Spec id="check" title="Complete control" note="A raised square key. Done means it stays pressed in and lights up cyan.">
          <div className={`${styles.specimen} ${styles.states}`}>
            <State label="Rest"><Checkbox label="Example, rest" /></State>
            <State label="Hover"><Checkbox label="Example, hover" previewState="hover" /></State>
            <State label="Pressed"><Checkbox label="Example, pressed" previewState="pressed" /></State>
            <State label="Done"><Checkbox label="Example, done" defaultChecked /></State>
            <State label="Focus"><Checkbox label="Example, focus" previewState="focus" /></State>
            <State label="Disabled"><Checkbox label="Example, disabled" disabled /></State>
          </div>
        </Spec>

        <Spec id="toggle" title="Toggle" note="A raised block riding in a sunk track. On: it slides right and the track lights magenta.">
          <div className={`${styles.specimen} ${styles.states} ${styles.statesWide}`}>
            <State label="Off"><Toggle label="Ends on a date" /></State>
            <State label="On"><Toggle label="Ends on a date" defaultChecked /></State>
            <State label="Pressed"><Toggle label="Ends on a date" previewState="pressed" /></State>
            <State label="Focus"><Toggle label="Ends on a date" previewState="focus" /></State>
            <State label="Disabled"><Toggle label="Ends on a date" disabled /></State>
          </div>
        </Spec>

        <Spec id="seg" title="Segmented control" note="A row of separate keys. The chosen one is latched down and lit; the others stand proud. Filter keys are the small kind, in a row that scrolls sideways on the phone.">
          <div className={styles.specimen}>
            <div className={`${styles.cols} ${styles.cols2}`}>
              <SegmentedControl
                legend="Default"
                name="demo-who"
                value={who}
                onChange={setWho}
                options={[
                  { value: "all", label: "Everyone" },
                  { value: "mine", label: "Mine" },
                  { value: "sam", label: "Sam" },
                ]}
              />
              <SegmentedControl
                legend="Weekdays (multi-select)"
                name="demo-days"
                multiple
                days
                value={days}
                onChange={setDays}
                options={[
                  { value: "mo", label: "Mo", accessibleName: "Monday" },
                  { value: "tu", label: "Tu", accessibleName: "Tuesday" },
                  { value: "we", label: "We", accessibleName: "Wednesday" },
                  { value: "th", label: "Th", accessibleName: "Thursday" },
                  { value: "fr", label: "Fr", accessibleName: "Friday" },
                ]}
              />
              <FilterKeys
                legend="Filter keys"
                name="demo-room"
                value={room}
                onChange={setRoom}
                options={[
                  { value: "any", label: "Any room" },
                  { value: "garage", label: "Garage" },
                  { value: "attic", label: "Attic" },
                ]}
              />
            </div>
          </div>
          <div className={`${styles.specimen} ${styles.states}`}>
            {(
              [
                ["Rest", undefined, false, false],
                ["Hover", "hover", false, false],
                ["Pressed", "pressed", false, false],
                ["Selected", undefined, true, false],
                ["Focus", "focus", false, false],
                ["Disabled", undefined, false, true],
              ] as const
            ).map(([label, previewState, selected, disabled]) => (
              <State key={label} label={label}>
                <SegmentedControl
                  legend={`Example, ${label.toLowerCase()}`}
                  hideLegend
                  name={`demo-state-${label}`}
                  value={selected ? "garage" : ""}
                  onChange={() => {}}
                  options={[{ value: "garage", label: "Garage", previewState, disabled }]}
                />
              </State>
            ))}
          </div>
        </Spec>

        <Spec id="fields" title="Input and select" note="You type into a well, so text inputs are sunk into the page. You press a select, so it is raised like a key.">
          <div className={styles.specimen}>
            <div className={`${styles.cols} ${styles.cols2}`}>
              <TextInput label="Title" defaultValue="Clean gutters" />
              <TextInput label="Title · empty" placeholder="What needs doing?" />
              <TextInput label="Focus" defaultValue="Test smoke detectors" previewState="focus" />
              <TextInput label="Disabled" defaultValue="Change AC filter" disabled />
              <TextInput label="Notes" multiline defaultValue="Filters are on the shelf above the dryer." hint="Optional. Shown when the task is opened." />
              <TextInput label="Interval" look="num" type="number" defaultValue="3" />
            </div>
          </div>
          <div className={`${styles.specimen} ${styles.states}`}>
            {states.map(([label, previewState, disabled]) => (
              <State key={label} label={label}>
                <Select aria-label={`Room, ${label.toLowerCase()}`} previewState={previewState} disabled={disabled}>
                  <option>Garage</option>
                  <option>Kitchen</option>
                  <option>Attic</option>
                  <option>Garden</option>
                </Select>
              </State>
            ))}
          </div>
        </Spec>

        <Spec id="chips" title="Chips" note="Chips are information, not controls, so they lie flat. People carry a coloured initial block; rooms carry a cyan outline.">
          <div className={`${styles.specimen} ${styles.row}`}>
            <Chip variant="person" name="Julien" color="magenta" />
            <Chip variant="person" name="Sam" color="yellow" />
            <Chip variant="person" name="Noor" color="lime" />
            <Chip variant="person" name="Vera" color="violet" />
            <Chip variant="person" name="Ines" color="sky" />
            <Chip variant="room" name="Kitchen" />
            <Chip variant="room" name="Garage" />
            <Chip variant="room" name="Attic" />
            <Chip variant="none" />
          </div>
        </Spec>

        <Spec id="task" title="Task row" note="Same row whether the task is for today or still open from an earlier day: the date is stated in plain text and nothing changes colour. Specimen text only; no task data.">
          <div className={`${styles.specimen} ${styles.onPage}`}>
            <ul className={styles.tasks}>
              <TaskCard
                title="Bulk trash to the curb"
                href="/tasks/new"
                meta="First Wednesday, every 3 months"
                chips={<><Chip variant="person" name="Julien" /><Chip variant="room" name="Garage" /></>}
                onDiscard={() => {}}
              />
              <TaskCard title="Clean gutters" href="/tasks/new" meta="Since Sun 29 Nov · one-off" chips={<Chip variant="room" name="Garden" />} onDiscard={() => {}} />
              <TaskCard title="Test smoke detectors" href="/tasks/new" meta="The 2nd, every 6 months · nobody, no room" onDiscard={() => {}} />
              <TaskCard title="Wipe the fridge shelves" href="/tasks/new" meta="Done" status="done" chips={<Chip variant="room" name="Kitchen" />} />
            </ul>
          </div>
        </Spec>

        <Spec id="undo" title="Undo window" note="Completing or discarding never asks first. The row stays where it is for six seconds with an Undo key, a thin bar drains along its bottom edge, then the row folds away. Discarded rows go dashed and quiet. With reduced motion the bar is not shown.">
          <div className={`${styles.specimen} ${styles.onPage}`}>
            <ul className={styles.tasks}>
              <TaskCard
                title="Water the fiddle-leaf"
                href="/tasks/new"
                meta="Done by Julien just now"
                status="done-pending"
                chips={<Chip variant="person" name="Sam" color="yellow" />}
                undo={<UndoRow kind="done" frozenAt={0.6} />}
              />
              <TaskCard
                title="Clean gutters"
                href="/tasks/new"
                meta="Since Sun 29 Nov · one-off"
                status="discarded-pending"
                chips={<Chip variant="room" name="Garden" />}
                undo={<UndoRow kind="discarded" frozenAt={0.35} />}
              />
            </ul>
            <Label as="p" className={styles.sub}>Above: done, pending · discarded, pending</Label>
          </div>
        </Spec>

        <Spec id="empty" title="Empty state" note="Neutral and warm. It says what is (not) there and, when a filter caused it, offers a way back. It never congratulates, counts or keeps score.">
          <div className={`${styles.cols} ${styles.cols2}`}>
            <EmptyState iconPath="M8 1l7 6h-2v8H9v-4H7v4H3V7H1z" title="Nothing planned for today">
              The house can look after itself for a bit.
            </EmptyState>
            <EmptyState
              iconPath="M1 2h2v2H1zM5 2h10v2H5zM1 7h2v2H1zM5 7h10v2H5zM1 12h2v2H1zM5 12h10v2H5z"
              title="No tasks match"
              action={<Button variant="quiet" size="sm">Show every task</Button>}
            >
              Try another word, or clear the filters to see every task.
            </EmptyState>
          </div>
        </Spec>

        <Spec id="section" title="Section header" note="A cyan heading over a rule, with a small pixel note on the right.">
          <div className={`${styles.specimen} ${styles.onPage} ${styles.maxw}`}>
            <SectionHeader title="Today" note="Wednesday" />
            <SectionHeader title="Still open" note="From earlier days" />
          </div>
        </Spec>

        <Spec id="nav" title="Navigation" note="On the phone the bottom bar holds Now, Upcoming, All tasks and the magenta Add key at the thumb end; House is a key in the top bar. On the computer all four stack in the left rail and Add task sits in each page header. The current screen is the key held down.">
          <div className={`${styles.specimen} ${styles.onPage}`}>
            <nav className={styles.navSpecimen} aria-label="Navigation example">
              <a href="#nav" className={navStyles.item} aria-current="page"><Icon name="now" />Now</a>
              <a href="#nav" className={navStyles.item}><Icon name="upcoming" />Upcoming</a>
              <a href="#nav" className={navStyles.item}><Icon name="tasks" />All tasks</a>
              <a href="#nav" className={`${navStyles.item} ${navStyles.addItem}`}><Icon name="add" />Add</a>
            </nav>
            <div className={styles.row} style={{ marginTop: 18 }}>
              <Label>Phone top bar:</Label>
              <ButtonLink to="#nav" variant="quiet" size="sm" className={navStyles.railHouse}><Icon name="house" />House</ButtonLink>
              <ButtonLink to="#nav" variant="quiet" size="sm" className={navStyles.railHouse} aria-current="page"><Icon name="house" />House</ButtonLink>
              <Label>Rest · current</Label>
            </div>
          </div>
        </Spec>

        <Spec id="dialog" title="Dialog" note="Floats on a magenta slab above a dimmed page. Kept for actions that cannot be undone. Focus moves in, Tab stays inside, Escape closes. The safe choice is the plain key; the copy states what happens and nothing else.">
          <div className={`${styles.specimen} ${styles.onPage}`}>
            <DialogSurface
              specimen
              barLabel="Delete task"
              title="Delete this task?"
              actions={
                <>
                  <Button variant="quiet" tabIndex={-1}>Keep it</Button>
                  <Button variant="discard" tabIndex={-1}>Delete task</Button>
                </>
              }
            >
              <p>
                <b style={{ color: "var(--text-strong)" }}>Bulk trash to the curb</b> leaves every list and nothing new turns up. This cannot be undone. If you only need a break from it, pause it instead.
              </p>
            </DialogSurface>
            <p style={{ marginTop: 22 }}>
              <Button variant="secondary" onClick={() => setOpen(true)}>Open it for real</Button>
            </p>
          </div>
          <Dialog
            open={open}
            onClose={() => setOpen(false)}
            barLabel="Delete task"
            title="Delete this task?"
            actions={
              <>
                <Button variant="quiet" onClick={() => setOpen(false)}>Keep it</Button>
                <Button variant="discard" onClick={() => setOpen(false)}>Delete task</Button>
              </>
            }
          >
            <p>This is a demonstration; nothing is deleted.</p>
          </Dialog>
        </Spec>

        <Spec id="server" title="Server link" note="Development only. Proves the link to the API; it is not part of any screen.">
          <div className={`${styles.specimen} ${styles.onPage}`}>
            <Health />
          </div>
        </Spec>
      </main>
    </div>
  );
}
