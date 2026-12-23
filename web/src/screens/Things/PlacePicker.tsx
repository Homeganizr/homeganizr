import { useEffect, useRef, useState } from "react";
import { useTranslation } from "react-i18next";
import { Button } from "../../components/Button/Button";
import { TextInput } from "../../components/TextInput/TextInput";
import { matches } from "../../places/search";
import type { Place } from "../../places/queries";
import { chainOf, childrenOf, homeOf } from "../../places/tree";
import { useAnnouncer } from "../House/useAnnouncer";
import styles from "./PlacePicker.module.css";

type Props = {
  places: Place[];
  /** The level the picker opens at; Home when that place is not there. */
  start: string | undefined;
  /** The words of the confirm key for the place being looked at. */
  confirmLabel: (here: Place) => string;
  /** Why the place being looked at cannot be chosen: the confirm key is then off, and the words are shown. */
  refusal?: (here: Place, chain: Place[]) => string | null;
  /** A line under a place's name in the list, for one that cannot be chosen. */
  keyNote?: (place: Place) => string | null;
  /** A request is on its way: the keys show it. */
  busy?: boolean;
  /** Why the server refused the last choice. */
  problem?: string | null;
  /** The member went to another level: what was said about the last choice goes. */
  onBrowse?: () => void;
  onCancel: () => void;
  onConfirm: (to: Place) => void;
};

export const pathSeparator = " › ";
const searchPath = "M2 2h8v2H4v6H2zM4 10h6v2H4zM10 4h2v6h-2zM12 12h2v2h-2zM10 10h2v2h-2z";

/**
 * Choosing a place, one level at a time: the path on top, the places of that level, a search to jump. It is used to move
 * a place and to say where a task is. None of its keys submits a form.
 */
export function PlacePicker(props: Props) {
  const { places, start, confirmLabel, refusal, keyNote, busy, problem, onBrowse, onCancel, onConfirm } = props;
  const { t } = useTranslation();
  const home = homeOf(places)!;
  // The level browsed, as the path down to it: if it is removed elsewhere, the nearest place above it takes over.
  const [trail, setTrail] = useState(() => chainOf(places, start ?? home.id).map((place) => place.id));
  const [query, setQuery] = useState("");
  const { say, region } = useAnnouncer();
  const here = trail.reduce((found, id) => places.find((place) => place.id === id) ?? found, home);
  const chain = chainOf(places, here.id);
  if (chain.length !== trail.length || chain.some((place, at) => place.id !== trail[at]))
    setTrail(chain.map((place) => place.id));
  const refused = refusal?.(here, chain) ?? null;
  const note = refused ?? problem;

  // Focus goes to the path's last key once a level was chosen: the pressed key has gone.
  const root = useRef<HTMLDivElement>(null);
  const [level, setLevel] = useState(0);
  useEffect(() => {
    if (level > 0) root.current?.querySelector<HTMLElement>("[aria-current]")?.focus();
  }, [level]);

  function go(id: string) {
    setTrail(chainOf(places, id).map((place) => place.id));
    setQuery("");
    setLevel((n) => n + 1);
    onBrowse?.();
    say(
      t("picker.chosenSaid", {
        path: chainOf(places, id)
          .map((place) => place.name)
          .join(pathSeparator),
      }),
    );
  }

  const term = query.trim();
  const found = term ? places.filter((place) => matches(place.name, term)) : childrenOf(places, here.id);

  return (
    <div ref={root} className={styles.picker}>
      <div className={styles.scroll}>
        <div className={styles.top}>
          <div className={styles.search}>
            <svg className={styles.searchIcon} viewBox="0 0 16 16" aria-hidden="true">
              <path d={searchPath} />
            </svg>
            <TextInput
              type="search"
              label={t("picker.find")}
              hideLabel
              placeholder={t("picker.find")}
              autoComplete="off"
              value={query}
              onChange={(event) => setQuery(event.target.value)}
              onKeyDown={(event) => {
                // Enter in a search field does nothing: the picker is used from inside a form.
                if (event.key === "Enter") event.preventDefault();
                // Escape empties the search first; the dialog hears the next one.
                if (event.key !== "Escape" || query === "") return;
                event.preventDefault();
                event.stopPropagation();
                setQuery("");
              }}
            />
          </div>
          {term ? null : (
            <nav className={styles.path} aria-label={t("places.pathLabel")}>
              {chain.map((place) => (
                <span key={place.id} className={styles.step}>
                  <Button
                    size="sm"
                    className={styles.pathKey}
                    aria-current={place.id === here.id ? "location" : undefined}
                    data-autofocus={place.id === here.id || undefined}
                    onClick={() => go(place.id)}
                  >
                    {place.name}
                  </Button>
                </span>
              ))}
            </nav>
          )}
        </div>
        <ul className={styles.list}>
          {found.map((place) => (
            <li key={place.id}>
              <Button block className={styles.key} onClick={() => go(place.id)}>
                <span className={styles.name}>
                  {place.name}
                  {term || keyNote?.(place) ? (
                    <span className={styles.sub}>
                      {term
                        ? chainOf(places, place.id)
                            .map((step) => step.name)
                            .join(pathSeparator)
                        : keyNote?.(place)}
                    </span>
                  ) : null}
                </span>
                {term ? null : <span className={styles.go} aria-hidden="true" />}
              </Button>
            </li>
          ))}
          {found.length === 0 ? (
            <li className={styles.none}>{term ? t("picker.noMatch") : t("picker.noneInside", { name: here.name })}</li>
          ) : null}
        </ul>
      </div>
      <div className={styles.foot}>
        <p className={styles.chosen}>
          {t("picker.chosen")} <b>{chain.map((place) => place.name).join(pathSeparator)}</b>
        </p>
        <div role="status" aria-live="polite">
          {note ? (
            <p className={styles.note}>
              <span className={styles.noteText}>{note}</span>
            </p>
          ) : null}
        </div>
        <div className={styles.keys}>
          <Button onClick={onCancel} aria-disabled={busy || undefined}>
            {t("places.cancelKey")}
          </Button>
          <Button
            variant="primary"
            aria-disabled={busy || refused !== null || undefined}
            onClick={() => {
              if (refused === null) onConfirm(here);
            }}
          >
            {confirmLabel(here)}
          </Button>
        </div>
      </div>
      {region}
    </div>
  );
}
