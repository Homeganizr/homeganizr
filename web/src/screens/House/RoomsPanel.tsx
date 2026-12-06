import { useEffect, useId, useRef, useState, type FocusEvent, type FormEvent } from "react";
import { useTranslation } from "react-i18next";
import { DndContext, PointerSensor, closestCenter, useSensor, useSensors, type DragEndEvent } from "@dnd-kit/core";
import { SortableContext, arrayMove, verticalListSortingStrategy } from "@dnd-kit/sortable";
import { Button } from "../../components/Button/Button";
import { Dialog } from "../../components/Dialog/Dialog";
import { EmptyState } from "../../components/EmptyState/EmptyState";
import { TextInput } from "../../components/TextInput/TextInput";
import { useSingleShot } from "../../lib/useSingleShot";
import { dropOrder } from "../../rooms/dropOrder";
import { refusalOf, useAddRoom, useRemoveRoom, useReorderRooms, useRooms, type Room } from "../../rooms/queries";
import { Panel } from "./Panel";
import { RoomNote, type NameProblem } from "./RoomNote";
import { RoomRow, tooLong, type Move } from "./RoomRow";
import { useAnnouncer } from "./useAnnouncer";
import styles from "./RoomsPanel.module.css";

const housePath = "M8 1l7 6h-2v8H9v-4H7v4H3V7H1z";

/** What takes focus once the screen has been drawn again: a neighbouring row's key, a handle, or the add field. */
type FocusTarget = { room: string; key: "rename" | "handle" } | "add";

// The pointer drag has no spoken announcements of its own: where the room lands is said when it is dropped.
const noAnnouncements = {
  onDragStart: () => undefined,
  onDragMove: () => undefined,
  onDragOver: () => undefined,
  onDragEnd: () => undefined,
  onDragCancel: () => undefined,
};

/** The Rooms panel: list, add, rename in place, move, remove. */
export function RoomsPanel() {
  const { t } = useTranslation();
  const rooms = useRooms();
  const list = rooms.data;
  const { say, region } = useAnnouncer();
  const headingId = useId();
  const helpId = useId();
  const addNoteId = useId();
  const panel = useRef<HTMLDivElement>(null);
  const addField = useRef<HTMLFormElement>(null);

  const addRoom = useAddRoom();
  const removeRoom = useRemoveRoom();
  const addOnce = useSingleShot();
  const removeOnce = useSingleShot();
  const [reorderNote, setReorderNote] = useState<"rooms_changed" | "failed" | null>(null);
  const reorder = useReorderRooms(setReorderNote);

  const [name, setName] = useState("");
  /** What the field holds now, for a request that settles later (see addSubmit). */
  const nameNow = useRef("");
  const changeName = (value: string) => {
    nameNow.current = value;
    setName(value);
  };
  /** Which opening of the remove confirmation this is; a request that settles later acts only on its own. */
  const confirmation = useRef(0);
  const [addProblem, setAddProblem] = useState<NameProblem | null>(null);
  const [adding, setAdding] = useState(false);
  const [removing, setRemoving] = useState<Room | null>(null);
  const [removeProblem, setRemoveProblem] = useState(false);
  /** The order shown while a room is being dragged, so that a live message does not make it jump under the pointer. */
  const [frozen, setFrozen] = useState<string[] | null>(null);

  const sensors = useSensors(useSensor(PointerSensor, { activationConstraint: { distance: 4 } }));

  const focusAfter = useRef<FocusTarget | null>(null);
  const [focusNonce, setFocusNonce] = useState(0);
  const askFocus = (target: FocusTarget) => {
    focusAfter.current = target;
    setFocusNonce((n) => n + 1);
  };
  useEffect(() => {
    const target = focusAfter.current;
    if (!target) return;
    focusAfter.current = null;
    const found =
      target === "add"
        ? addField.current?.querySelector("input")
        : panel.current?.querySelector<HTMLElement>(`[data-room-id="${target.room}"] [data-room-key="${target.key}"]`);
    (found ?? addField.current?.querySelector("input"))?.focus();
  }, [focusNonce]);

  const shown = list && frozen ? frozen.flatMap((id) => list.find((room) => room.id === id) ?? []) : list;

  // Where the keyboard was in the list, so that a row removed by someone else does not leave focus on the page.
  const lastFocus = useRef<{ room: string; key: "rename" | "handle"; order: string[] } | null>(null);
  const shownIds = shown?.map((room) => room.id) ?? [];
  const shownKey = shownIds.join(",");
  function rememberFocus(event: FocusEvent<HTMLDivElement>) {
    const target = event.target as HTMLElement;
    const room = target.closest<HTMLElement>("[data-room-id]")?.dataset.roomId;
    lastFocus.current = room ? { room, key: target.dataset.roomKey === "handle" ? "handle" : "rename", order: shownIds } : null;
  }
  function forgetFocus(event: FocusEvent<HTMLDivElement>) {
    if ((event.target as HTMLElement).isConnected) lastFocus.current = null; // a real move away, not a row that went
  }
  useEffect(() => {
    const was = lastFocus.current;
    if (!was || shownKey.split(",").includes(was.room)) return;
    lastFocus.current = null;
    const active = document.activeElement;
    if (active && active !== document.body) return; // focus is somewhere that still exists
    const now = shownKey.split(",");
    const at = was.order.indexOf(was.room);
    const neighbour = [...was.order.slice(at + 1), ...was.order.slice(0, at).reverse()].find((id) => now.includes(id));
    askFocus(neighbour ? { room: neighbour, key: was.key } : "add");
  }, [shownKey]);

  function addSubmit(event: FormEvent) {
    event.preventDefault();
    const wanted = name.trim();
    if (!wanted || tooLong(wanted)) {
      setAddProblem("invalid_name");
      addField.current?.querySelector("input")?.focus();
      return;
    }
    const submitted = nameNow.current;
    void addOnce(async () => {
      setAdding(true);
      try {
        const room = await addRoom(wanted);
        if (nameNow.current === submitted) {
          changeName(""); // only what was submitted is cleared, not what was typed since
          setAddProblem(null);
        }
        addField.current?.querySelector("input")?.focus(); // ready for the next one, whether Add or Enter was pressed
        say(t("rooms.added", { name: room.name }));
      } catch (error) {
        if (nameNow.current !== submitted) return; // the field holds something else now: the refusal is not about it
        const reason = refusalOf(error);
        setAddProblem(reason === "invalid_name" || reason === "room_name_taken" || reason === "too_many_rooms" ? reason : "failed");
        addField.current?.querySelector("input")?.focus();
      } finally {
        setAdding(false);
      }
    });
  }

  function moveRoom(id: string, move: Move) {
    if (!list) return;
    const ids = list.map((room) => room.id);
    const from = ids.indexOf(id);
    if (from < 0) return;
    const to = move === "first" ? 0 : move === "last" ? ids.length - 1 : Math.min(Math.max(from + move, 0), ids.length - 1);
    askFocus({ room: id, key: "handle" }); // moving a row in the page can drop focus; put it back
    if (to === from) return;
    setReorderNote(null);
    reorder(arrayMove(ids, from, to));
    say(t("rooms.moved", { name: list[from]!.name, position: to + 1, total: ids.length }));
  }

  function onDragEnd({ active, over }: DragEndEvent) {
    setFrozen(null);
    if (!list || !shown || !over || active.id === over.id) return;
    const moved = String(active.id);
    const next = dropOrder(
      shown.map((room) => room.id), // what the member saw
      list.map((room) => room.id), // what is true now
      moved,
      String(over.id),
    );
    if (!next) return; // nothing to move, or a room that is gone has nowhere to land
    setReorderNote(null);
    reorder(next);
    say(t("rooms.moved", { name: list.find((room) => room.id === moved)!.name, position: next.indexOf(moved) + 1, total: next.length }));
  }

  function askRemove(room: Room) {
    confirmation.current += 1;
    setRemoving(room);
  }

  function confirmRemove() {
    const room = removing;
    if (!room || !list) return;
    const mine = confirmation.current;
    const ids = list.map((r) => r.id);
    const at = ids.indexOf(room.id);
    const neighbour = ids[at + 1] ?? ids[at - 1];
    void removeOnce(async () => {
      try {
        await removeRoom(room.id);
      } catch (error) {
        // already gone is as good as removed
        if (refusalOf(error) !== "room_not_found") return confirmation.current === mine ? setRemoveProblem(true) : undefined;
      }
      say(t("rooms.removed", { name: room.name }));
      if (confirmation.current !== mine) return; // the confirmation was dismissed or is another room's now: leave it
      confirmation.current += 1;
      setRemoveProblem(false);
      setRemoving(null);
      askFocus(neighbour ? { room: neighbour, key: "rename" } : "add");
    });
  }

  function closeRemove() {
    confirmation.current += 1;
    setRemoving(null);
    setRemoveProblem(false);
  }

  return (
    <Panel id={headingId} title={t("rooms.title")}>
      <div ref={panel} onFocus={rememberFocus} onBlur={forgetFocus}>
        <p className={styles.hint}>{t("rooms.hint")}</p>
        <p id={helpId} className="sr-only">
          {t("rooms.handleHelp")}
        </p>

        {rooms.isPending ? <p className={styles.hint}>{t("rooms.loading")}</p> : null}
        {rooms.isError && !list ? (
          <EmptyState
            title={t("rooms.loadFailed")}
            action={
              <Button size="sm" onClick={() => void rooms.refetch()}>
                {t("rooms.retry")}
              </Button>
            }
          />
        ) : null}

        {shown && shown.length > 0 ? (
          <DndContext
            sensors={sensors}
            collisionDetection={closestCenter}
            accessibility={{ announcements: noAnnouncements, screenReaderInstructions: { draggable: "" } }}
            onDragStart={() => setFrozen(list?.map((room) => room.id) ?? null)}
            onDragCancel={() => setFrozen(null)}
            onDragEnd={onDragEnd}
          >
            <SortableContext items={shown.map((room) => room.id)} strategy={verticalListSortingStrategy}>
              <ul className={styles.rows}>
                {shown.map((room) => (
                  <RoomRow
                    key={room.id}
                    room={room}
                    helpId={helpId}
                    say={say}
                    onMove={(move) => moveRoom(room.id, move)}
                    onRemove={askRemove}
                  />
                ))}
              </ul>
            </SortableContext>
          </DndContext>
        ) : null}
        {shown && shown.length === 0 ? (
          <EmptyState iconPath={housePath} title={t("rooms.emptyTitle")}>
            {t("rooms.emptyText")}
          </EmptyState>
        ) : null}

        <div role="status" aria-live="polite">
          {reorderNote ? (
            <p className={`${styles.fieldNote} ${styles.listNote}`}>
              {reorderNote === "rooms_changed" ? t("rooms.reorderChanged") : t("rooms.reorderFailed")}
            </p>
          ) : null}
        </div>

        <form ref={addField} className={styles.add} onSubmit={addSubmit} noValidate>
          <div>
            <TextInput
              label={t("rooms.addLabel")}
              placeholder={t("rooms.addPlaceholder")}
              value={name}
              autoComplete="off"
              aria-invalid={addProblem ? true : undefined}
              aria-describedby={addProblem ? addNoteId : undefined}
              onChange={(event) => {
                changeName(event.target.value);
                setAddProblem(null);
              }}
              action={
                <Button type="submit" variant="secondary" aria-disabled={adding || undefined}>
                  {t("rooms.addKey")}
                </Button>
              }
            />
            <RoomNote id={addNoteId} problem={addProblem} />
          </div>
        </form>
      </div>
      {region}

      <Dialog
        open={removing !== null}
        onClose={closeRemove}
        barLabel={t("rooms.removeBar")}
        title={t("rooms.removeTitle", { name: removing?.name ?? "" })}
        actions={
          <>
            <Button data-autofocus onClick={closeRemove}>
              {t("rooms.keepKey")}
            </Button>
            <Button variant="discard" onClick={confirmRemove}>
              {t("rooms.removeConfirmKey")}
            </Button>
          </>
        }
      >
        <p>{t("rooms.removeText")}</p>
        <div role="status" aria-live="polite">
          {removeProblem ? <p className={styles.fieldNote}>{t("rooms.noteFailed")}</p> : null}
        </div>
      </Dialog>
    </Panel>
  );
}
