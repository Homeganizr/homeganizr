import { useEffect, useId, useRef, useState, type ReactNode } from "react";
import { useTranslation } from "react-i18next";
import { Link, useNavigate, useParams, useSearchParams } from "react-router";
import { Button, ButtonLink } from "../../components/Button/Button";
import { Dialog } from "../../components/Dialog/Dialog";
import { EmptyState } from "../../components/EmptyState/EmptyState";
import { Heading, Label } from "../../components/Type/Type";
import { SectionHeader } from "../../components/SectionHeader/SectionHeader";
import { useSingleShot } from "../../lib/useSingleShot";
import { refusalOf, useDeletePlace, useMovePlace, usePlaces, type Place } from "../../places/queries";
import { chainOf, childrenOf, clashOnDelete, heightOf, pathLimit, sameName } from "../../places/tree";
import { useAnnouncer } from "../House/useAnnouncer";
import { AddPlaceForm } from "./AddPlaceForm";
import { ItemsSection } from "./ItemsSection";
import { PlacePicker } from "./PlacePicker";
import { PlacePicture } from "./PlacePicture";
import { RenameForm } from "./RenameForm";
import { SortableList } from "./SortableList";
import { useKeptFocus } from "./useKeptFocus";
import { useSiblingOrder } from "./useSiblingOrder";
import styles from "./Things.module.css";

/** One place: its path, its keys and the places inside it. */
export function PlaceScreen() {
  const { placeId = "" } = useParams();
  // The announcer stays while the screen goes from one place to another (a delete goes up a level).
  const { say, region } = useAnnouncer();
  return (
    <>
      <PlacePage key={placeId} placeId={placeId} say={say} />
      {region}
    </>
  );
}

function PlacePage({ placeId, say }: { placeId: string; say: (text: string) => void }) {
  // This member's own delete, on its way: the live signal may take the place away before the answer, and the page
  // keeps showing what it asked about until the answer moves the member up.
  const [held, setHeld] = useState<Place[] | null>(null);
  return (
    <PlaceLoader placeId={placeId} held={held}>
      {(place, places, readAt) => <Found place={place} places={places} readAt={readAt} say={say} hold={setHeld} />}
    </PlaceLoader>
  );
}

type LoaderProps = {
  placeId: string;
  /** A list to show in place of the last read one. */
  held?: Place[] | null;
  children: (place: Place, places: Place[], readAt: number) => ReactNode;
};

/** A place of the household's list, once it is read; loading, failed or gone otherwise. */
export function PlaceLoader({ placeId, held, children }: LoaderProps) {
  const { t } = useTranslation();
  const places = usePlaces();
  const once = useSingleShot();
  const list = held ?? places.data;
  const place = list?.find((other) => other.id === placeId);

  if (!place) {
    if (places.isPending || places.isFetching) return <p className={styles.dim}>{t("places.loading")}</p>;
    if (!list)
      return (
        <EmptyState
          title={t("places.loadFailed")}
          action={
            <Button size="sm" onClick={() => void once(async () => void (await places.refetch()))}>
              {t("places.retry")}
            </Button>
          }
        />
      );
    return <Gone />;
  }
  return children(place, list!, places.dataUpdatedAt);
}

function Gone() {
  const { t } = useTranslation();
  const heading = useRef<HTMLDivElement>(null);
  // Deleted elsewhere while the member was on it: focus would be left on the page.
  useEffect(() => {
    if (document.activeElement === document.body) heading.current?.querySelector("a")?.focus();
  }, []);
  return (
    <div ref={heading}>
      <Heading look="h1">{t("places.gone")}</Heading>
      <div className={styles.placeKeys}>
        <ButtonLink to="/things" variant="primary" size="sm">
          {t("places.goneAction")}
        </ButtonLink>
      </div>
    </div>
  );
}

type FoundProps = {
  place: Place;
  places: Place[];
  readAt: number;
  say: (text: string) => void;
  hold: (places: Place[] | null) => void;
};

function Found({ place, places, readAt, say, hold }: FoundProps) {
  const { t } = useTranslation();
  const navigate = useNavigate();
  const [params] = useSearchParams();
  const mark = params.get("mark");
  const chain = chainOf(places, place.id);
  const parent = chain.at(-2);
  const isRoom = chain.length === 2;
  const children = childrenOf(places, place.id);
  const order = useSiblingOrder(places, readAt, say);
  const headingId = useId();
  const helpId = useId();
  const addForm = useRef<HTMLFormElement>(null);
  const renameKey = useRef<HTMLButtonElement>(null);
  const focus = useKeptFocus(
    children.map((child) => child.id),
    () => addForm.current?.querySelector("input")?.focus(),
  );

  // Rename: back to its key once the form has gone.
  const [renaming, setRenaming] = useState(false);
  const backToRename = useRef(false);
  useEffect(() => {
    if (renaming || !backToRename.current) return;
    backToRename.current = false;
    renameKey.current?.focus();
  }, [renaming]);

  const movePlace = useMovePlace();
  const deletePlace = useDeletePlace();
  const busy = useRef(false);
  const [pending, setPending] = useState(false);
  const [moving, setMoving] = useState(false);
  const [moveProblem, setMoveProblem] = useState<string | null>(null);
  const [confirming, setConfirming] = useState(false);
  const [deleteProblem, setDeleteProblem] = useState(false);
  /** Why the delete cannot happen, shown on the page: the name that would meet itself one level up, if known. */
  const [blocked, setBlocked] = useState<{ child?: string } | null>(null);

  const clash = clashOnDelete(places, place.id);

  function askDelete() {
    setDeleteProblem(false);
    if (clash) return setBlocked({ child: clash.name });
    setBlocked(null);
    setConfirming(true);
  }

  function closeDelete() {
    if (busy.current) return;
    setConfirming(false);
    setDeleteProblem(false);
  }

  function confirmDelete() {
    if (busy.current || !parent) return;
    busy.current = true;
    setPending(true);
    setDeleteProblem(false);
    hold(places);
    void (async () => {
      try {
        await deletePlace(place.id);
      } catch (error) {
        const reason = refusalOf(error);
        if (reason !== "place_not_found") {
          busy.current = false;
          setPending(false);
          hold(null);
          if (reason !== "moved_up_name_taken") return setDeleteProblem(true);
          setConfirming(false);
          return setBlocked({});
        }
      }
      say(t("places.deleted", { name: place.name }));
      void navigate(`/things/${parent.id}`, { replace: true });
    })();
  }

  /** The place being moved, and what is inside it, cannot be chosen. */
  const insideMoved = (id: string) => chainOf(places, id).some((step) => step.id === place.id);
  function moveRefusal(here: Place, path: Place[]): string | null {
    if (insideMoved(here.id)) return t("picker.insideItself");
    if (path.length + heightOf(places, place.id) > pathLimit) return t("places.noteTooDeep");
    if (childrenOf(places, here.id).some((other) => other.id !== place.id && sameName(other.name, place.name)))
      return t("picker.nameTaken", { parent: here.name, name: place.name });
    return null;
  }

  function closeMove() {
    if (busy.current) return;
    setMoving(false);
    setMoveProblem(null);
  }

  function confirmMove(to: Place) {
    if (busy.current) return;
    if (to.id === place.parent_id) return closeMove();
    busy.current = true;
    setPending(true);
    setMoveProblem(null);
    void (async () => {
      let problem: string | null = null;
      try {
        await movePlace({ placeId: place.id, parent: to.id });
        say(t("places.moved", { name: place.name, parent: to.name }));
      } catch (error) {
        const reason = refusalOf(error);
        const notes: Partial<Record<typeof reason, string>> = {
          place_inside_itself: t("picker.insideItself"),
          place_too_deep: t("places.noteTooDeep"),
          place_name_taken: t("picker.nameTaken", { parent: to.name, name: place.name }),
          parent_not_found: t("picker.parentGone"),
        };
        // Deleted elsewhere: the page follows the list.
        problem = reason === "place_not_found" ? null : (notes[reason] ?? t("places.noteFailed"));
      }
      busy.current = false;
      setPending(false);
      if (problem) return setMoveProblem(problem);
      setMoving(false);
    })();
  }

  // What the dialog says happens to what the place holds.
  const where = { parent: parent?.name ?? "" };
  const deleteText = isRoom
    ? children.length > 0
      ? t("places.deleteRoomFull", where)
      : t("places.deleteRoom", where)
    : children.length > 0
      ? t("places.deletePlaceFull", where)
      : t("places.deletePlace", where);

  return (
    <>
      <nav className={styles.crumbs} aria-label={t("places.pathLabel")}>
        <Link to="/things">{t("screens.things.title")}</Link>
        {chain.slice(0, -1).map((step) => (
          <span key={step.id}>
            <Link to={`/things/${step.id}`}>{step.name}</Link>
          </span>
        ))}
      </nav>
      <div className={styles.placeHead}>
        <Label as="p" tint="yellow" className={styles.kind}>
          {parent ? (isRoom ? t("places.kindRoom") : t("places.kindPlace")) : t("places.kindHome")}
        </Label>
        <div hidden={renaming}>
          <Heading look="h1">{place.name}</Heading>
        </div>
        {renaming ? (
          <RenameForm
            place={place}
            parentName={parent?.name ?? ""}
            say={say}
            onClose={() => {
              backToRename.current = true;
              setRenaming(false);
            }}
          />
        ) : (
          <div className={styles.placeKeys}>
            <Button ref={renameKey} size="sm" onClick={() => setRenaming(true)}>
              {t("places.renameKey")}
            </Button>
            {parent ? (
              <Button size="sm" onClick={() => setMoving(true)}>
                {t("places.moveKey")}
              </Button>
            ) : null}
            <ButtonLink to={`/things/${place.id}/label`} size="sm">
              {t("places.labelKey")}
            </ButtonLink>
            {parent ? (
              <>
                <Button variant="discard" size="sm" onClick={askDelete}>
                  {t("places.deleteKey")}
                </Button>
              </>
            ) : null}
          </div>
        )}
        <div role="status" aria-live="polite">
          {blocked && parent ? (
            <p className={`${styles.note} ${styles.listNote}`}>
              {blocked.child
                ? t("places.deleteBlocked", { name: place.name, parent: parent.name, child: blocked.child })
                : t("places.deleteBlockedUnknown", { name: place.name, parent: parent.name })}
            </p>
          ) : null}
        </div>
      </div>

      <div className={styles.columns}>
        <ItemsSection
          placeId={place.id}
          title={t("items.hereTitle")}
          empty={{ title: t("items.emptyTitle"), text: t("items.emptyText") }}
          mark={mark}
          say={say}
        />
        <div className={styles.board}>
          <section aria-labelledby={headingId}>
            <SectionHeader id={headingId} title={t("places.insideTitle")} />
            <p id={helpId} className="sr-only">
              {t("places.handleHelp")}
            </p>
            <div {...focus}>
              <SortableList
                parent={place.id}
                places={children}
                order={order}
                helpId={helpId}
                row={(child) => (
                  <Link to={`/things/${child.id}`} className={styles.name} data-place-key="name">
                    {child.name}
                  </Link>
                )}
              />
            </div>
            {children.length === 0 ? <p className={styles.dim}>{t("places.noneInside")}</p> : null}
            <div role="status" aria-live="polite">
              {order.note ? (
                <p className={`${styles.note} ${styles.listNote}`}>
                  {order.note === "places_changed" ? t("places.reorderChanged") : t("places.reorderFailed")}
                </p>
              ) : null}
            </div>
            {chain.length >= pathLimit ? (
              <p className={`${styles.note} ${styles.listNote}`}>{t("places.full")}</p>
            ) : (
              <AddPlaceForm
                formRef={addForm}
                parent={place}
                label={parent ? t("places.addInsideLabel") : t("places.addRoomLabel")}
                placeholder={parent ? t("places.addInsidePlaceholder") : t("places.addRoomPlaceholder")}
                say={say}
                onAdded={order.clearNote}
              />
            )}
          </section>
          <PlacePicture place={place} say={say} />
        </div>
      </div>

      <Dialog
        sheet
        open={moving}
        onClose={closeMove}
        barLabel={t("picker.moveTitle", { name: place.name })}
        title={t("picker.moveTitle", { name: place.name })}
      >
        <PlacePicker
          places={places}
          start={place.parent_id}
          confirmLabel={() => t("picker.moveHere")}
          refusal={moveRefusal}
          keyNote={(other) => (insideMoved(other.id) ? t("picker.cannotMoveHere") : null)}
          busy={pending}
          problem={moveProblem}
          onBrowse={() => setMoveProblem(null)}
          onCancel={closeMove}
          onConfirm={confirmMove}
        />
      </Dialog>

      <Dialog
        open={confirming}
        onClose={closeDelete}
        barLabel={t("places.deleteBar")}
        title={t("places.deleteTitle", { name: place.name })}
        actions={
          <>
            <Button data-autofocus onClick={closeDelete} aria-disabled={pending || undefined}>
              {t("places.keepKey")}
            </Button>
            <Button variant="discard" onClick={confirmDelete} aria-disabled={pending || undefined}>
              {t("places.deleteKey")}
            </Button>
          </>
        }
      >
        <p>{deleteText}</p>
        <div role="status" aria-live="polite">
          {deleteProblem ? <p className={styles.note}>{t("places.noteFailed")}</p> : null}
        </div>
      </Dialog>
    </>
  );
}
