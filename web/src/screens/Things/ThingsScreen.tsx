import { useId, useRef, useState } from "react";
import { useTranslation } from "react-i18next";
import { Link, useSearchParams } from "react-router";
import { useQueryClient, type QueryClient } from "@tanstack/react-query";
import { Button } from "../../components/Button/Button";
import { EmptyState } from "../../components/EmptyState/EmptyState";
import { SectionHeader } from "../../components/SectionHeader/SectionHeader";
import { useSingleShot } from "../../lib/useSingleShot";
import { usePlaces, type Place } from "../../places/queries";
import { childrenOf, homeOf } from "../../places/tree";
import { sessionEpoch } from "../../session/queries";
import { PageHead } from "../../shell/PageHead";
import { useAnnouncer } from "../House/useAnnouncer";
import { AddPlaceForm } from "./AddPlaceForm";
import { Find } from "./Find";
import { ItemsSection } from "./ItemsSection";
import { ListKeys } from "./ListKeys";
import { PlacePicture } from "./PlacePicture";
import { SortableList } from "./SortableList";
import { useKeptFocus } from "./useKeptFocus";
import { useSiblingOrder } from "./useSiblingOrder";
import styles from "./Things.module.css";

const newItemPath = (placeId: string) => `/things/items/new?place=${placeId}`;

/** Past this level the tree stops indenting. */
const indented = 5;

/** The branches this member closed, kept while they are signed in so that coming back shows the tree as it was. */
const closedBranches = new WeakMap<QueryClient, { epoch: number; ids: ReadonlySet<string> }>();

function useClosedBranches() {
  const queryClient = useQueryClient();
  const epoch = sessionEpoch(queryClient);
  const kept = () => {
    const held = closedBranches.get(queryClient);
    return held?.epoch === epoch ? held.ids : new Set<string>();
  };
  const [closed, setClosed] = useState(kept);
  const toggle = (id: string) => {
    const next = new Set(kept());
    if (!next.delete(id)) next.add(id);
    closedBranches.set(queryClient, { epoch, ids: next });
    setClosed(next);
  };
  return [closed, toggle] as const;
}

/** The Things screen: the home as a tree, Home at the top, the rooms under it. */
export function ThingsScreen() {
  const { t } = useTranslation();
  const places = usePlaces();
  const [params] = useSearchParams();
  const mark = params.get("mark");
  const list = places.data;
  const home = list && homeOf(list);
  const rooms = home ? childrenOf(list, home.id) : [];
  const { say, region } = useAnnouncer();
  const order = useSiblingOrder(list, places.dataUpdatedAt, say);
  const [closed, toggle] = useClosedBranches();
  const headingId = useId();
  const helpId = useId();
  const addForm = useRef<HTMLFormElement>(null);
  const once = useSingleShot();

  // The places drawn, top to bottom, for keeping the keyboard on the list.
  const shown: string[] = [];
  const walk = (parent: Place) => {
    for (const child of childrenOf(list!, parent.id)) {
      shown.push(child.id);
      if (!closed.has(child.id)) walk(child);
    }
  };
  if (home) walk(home);
  const focus = useKeptFocus(shown, () => addForm.current?.querySelector("input")?.focus());

  const name = (place: Place) => (
    <Link to={`/things/${place.id}`} className={styles.name} data-place-key="name">
      {place.name}
    </Link>
  );

  function branch(parent: Place, level: number) {
    return (
      <SortableList
        parent={parent.id}
        places={childrenOf(list!, parent.id)}
        order={order}
        helpId={helpId}
        className={level <= indented ? styles.branch : styles.flat}
        row={(place) => {
          const open = !closed.has(place.id);
          return (
            <>
              {name(place)}
              {childrenOf(list!, place.id).length > 0 ? (
                <Button
                  size="sm"
                  className={styles.fold}
                  aria-expanded={open}
                  aria-label={t("places.foldName", { name: place.name })}
                  data-place-key="fold"
                  onClick={() => toggle(place.id)}
                />
              ) : (
                <span className={styles.gap} />
              )}
            </>
          );
        }}
        below={(place) => (closed.has(place.id) ? null : branch(place, level + 1))}
      />
    );
  }

  return (
    <>
      <PageHead
        eyebrow={t("screens.things.eyebrow")}
        title={t("screens.things.title")}
        sub={t("screens.things.sub")}
        action={home ? { to: newItemPath(home.id), label: t("items.addKey") } : undefined}
      />
      <Find>
        <ListKeys />
        <div className={styles.columns}>
          <section className={styles.board} aria-labelledby={headingId}>
            <SectionHeader id={headingId} title={t("places.treeTitle")} />
            <p id={helpId} className="sr-only">
              {t("places.handleHelp")}
            </p>
            {places.isPending ? <p className={styles.dim}>{t("places.loading")}</p> : null}
            {places.isError && !list ? (
              <EmptyState
                title={t("places.loadFailed")}
                action={
                  <Button size="sm" onClick={() => void once(async () => void (await places.refetch()))}>
                    {t("places.retry")}
                  </Button>
                }
              />
            ) : null}
            {home ? (
              <>
                <div {...focus}>
                  <ul className={styles.tree}>
                    <li>
                      <div className={`${styles.row} ${styles.homeRow}`} data-place-id={home.id}>
                        {name(home)}
                        <span className={styles.gap} />
                      </div>
                      {branch(home, 1)}
                    </li>
                  </ul>
                </div>
                {rooms.length === 0 ? (
                  <div className={styles.below}>
                    <EmptyState title={t("places.emptyTitle")}>{t("places.emptyText")}</EmptyState>
                  </div>
                ) : null}
                <div role="status" aria-live="polite">
                  {order.note ? (
                    <p className={`${styles.note} ${styles.listNote}`}>
                      {order.note === "places_changed" ? t("places.reorderChanged") : t("places.reorderFailed")}
                    </p>
                  ) : null}
                </div>
                <AddPlaceForm
                  formRef={addForm}
                  parent={home}
                  label={t("places.addRoomLabel")}
                  placeholder={t("places.addRoomPlaceholder")}
                  say={say}
                  onAdded={order.clearNote}
                />
              </>
            ) : null}
          </section>
          {home ? (
            <div className={styles.board}>
              <ItemsSection
                placeId={home.id}
                title={t("items.homeTitle", { name: home.name })}
                note={t("items.homeNote")}
                empty={{ title: t("items.homeEmptyTitle"), text: t("items.homeEmptyText") }}
                mark={mark}
                say={say}
                addOnPhoneOnly
              />
              <PlacePicture place={home} title={t("picture.of", { name: home.name })} say={say} />
            </div>
          ) : null}
        </div>
      </Find>
      {region}
    </>
  );
}
