import { useState, type KeyboardEvent, type ReactNode } from "react";
import { useTranslation } from "react-i18next";
import { DndContext, PointerSensor, closestCenter, useSensor, useSensors, type DragEndEvent } from "@dnd-kit/core";
import { SortableContext, useSortable, verticalListSortingStrategy } from "@dnd-kit/sortable";
import { CSS } from "@dnd-kit/utilities";
import type { Place } from "../../places/queries";
import { Icon } from "../../shell/icons";
import type { Move, useSiblingOrder } from "./useSiblingOrder";
import styles from "./Things.module.css";

// The pointer drag has no spoken announcements of its own: where the place lands is said when it is dropped.
const noAnnouncements = {
  onDragStart: () => undefined,
  onDragMove: () => undefined,
  onDragOver: () => undefined,
  onDragEnd: () => undefined,
  onDragCancel: () => undefined,
};

const reduceMotion = () =>
  typeof window.matchMedia === "function" && window.matchMedia("(prefers-reduced-motion: reduce)").matches;

type ListProps = {
  parent: string;
  /** The places inside `parent`, in order. */
  places: Place[];
  order: ReturnType<typeof useSiblingOrder>;
  /** The element that explains the handles to a screen reader. */
  helpId: string;
  className?: string;
  /** What follows the handle in a place's row. */
  row: (place: Place) => ReactNode;
  /** Drawn under a place's row, and moved with it. */
  below?: (place: Place) => ReactNode;
};

/** The places inside one place, each dragged by its handle or moved with the arrow keys, among themselves only. */
export function SortableList({ parent, places, order, helpId, className, row, below }: ListProps) {
  /** The order shown while a row is being dragged, so that a live message does not make it jump under the pointer. */
  const [frozen, setFrozen] = useState<string[] | null>(null);
  const sensors = useSensors(useSensor(PointerSensor, { activationConstraint: { distance: 4 } }));
  const shown = frozen ? frozen.flatMap((id) => places.find((place) => place.id === id) ?? []) : places;

  function onDragEnd({ active, over }: DragEndEvent) {
    setFrozen(null);
    if (!over || active.id === over.id) return;
    order.drop(
      parent,
      shown.map((place) => place.id),
      String(active.id),
      String(over.id),
    );
  }

  if (shown.length === 0) return null;
  return (
    <DndContext
      sensors={sensors}
      collisionDetection={closestCenter}
      accessibility={{ announcements: noAnnouncements, screenReaderInstructions: { draggable: "" } }}
      onDragStart={() => setFrozen(places.map((place) => place.id))}
      onDragCancel={() => setFrozen(null)}
      onDragEnd={onDragEnd}
    >
      <SortableContext items={shown.map((place) => place.id)} strategy={verticalListSortingStrategy}>
        <ul className={className ?? styles.rows}>
          {shown.map((place) => (
            <SortableRow
              key={place.id}
              place={place}
              helpId={helpId}
              onMove={(move) => order.move(place, move)}
              below={below?.(place)}
            >
              {row(place)}
            </SortableRow>
          ))}
        </ul>
      </SortableContext>
    </DndContext>
  );
}

type RowProps = {
  place: Place;
  helpId: string;
  onMove: (move: Move) => void;
  children: ReactNode;
  below?: ReactNode;
};

const moves: Record<string, Move> = { ArrowUp: -1, ArrowDown: 1, Home: "first", End: "last" };

function SortableRow({ place, helpId, onMove, children, below }: RowProps) {
  const { t } = useTranslation();
  const { setNodeRef, setActivatorNodeRef, listeners, transform, transition, isDragging } = useSortable({
    id: place.id,
  });
  const style = {
    transform: CSS.Transform.toString(transform && { ...transform, x: 0 }),
    transition: reduceMotion() ? undefined : transition,
  };

  function onHandleKey(event: KeyboardEvent) {
    const move = moves[event.key];
    if (move === undefined) return;
    event.preventDefault();
    onMove(move);
  }

  return (
    <li ref={setNodeRef} style={style} className={isDragging ? styles.lifted : styles.item}>
      <div className={`${styles.row} ${isDragging ? styles.dragging : ""}`} data-place-id={place.id}>
        <button
          ref={setActivatorNodeRef}
          type="button"
          className={styles.handle}
          aria-label={t("places.handleName", { name: place.name })}
          aria-describedby={helpId}
          data-place-key="handle"
          {...listeners}
          onKeyDown={onHandleKey}
        >
          <Icon name="grip" />
        </button>
        {children}
      </div>
      {below}
    </li>
  );
}
