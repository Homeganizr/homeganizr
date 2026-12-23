import { useEffect, useRef, useState } from "react";
import { useTranslation } from "react-i18next";
import { Button } from "../../components/Button/Button";
import { TextInput } from "../../components/TextInput/TextInput";
import { matches } from "../../places/search";
import type { Place } from "../../places/queries";
import { chainOf, childrenOf, heightOf, homeOf, pathLimit, sameName } from "../../places/tree";
import { useAnnouncer } from "../House/useAnnouncer";
import styles from "./PlacePicker.module.css";

type Props = {
  places: Place[];
  /** The place being moved: it, and what is inside it, cannot be chosen. None when an item is being placed. */
  moving?: Place;
  /** The place browsed first: where what is moved is now. */
  start?: string;
  /** The words of the key that takes the place; "Move here" when left out. */
  confirmLabel?: string;
  /** A request is on its way: the keys show it. */
  busy: boolean;
  /** Why the server refused the last choice. */
  problem: string | null;
  onChoose: () => void;
  onCancel: () => void;
  onConfirm: (to: Place) => void;
};

const separator = " › ";
const searchPath = "M2 2h8v2H4v6H2zM4 10h6v2H4zM10 4h2v6h-2zM12 12h2v2h-2zM10 10h2v2h-2z";

/** Choosing a place, one level at a time: the path on top, the places of that level, a search to jump. */
export function PlacePicker(props: Props) {
  const { places, moving, start, confirmLabel, busy, problem, onChoose, onCancel, onConfirm } = props;
  const { t } = useTranslation();
  const home = homeOf(places)!;
  // The level browsed, as the path down to it: if it is removed elsewhere, the nearest place above it takes over.
  const [trail, setTrail] = useState(() =>
    chainOf(places, start ?? moving?.parent_id ?? home.id).map((place) => place.id),
  );
  const [query, setQuery] = useState("");
  const { say, region } = useAnnouncer();
  const here = trail.reduce((found, id) => places.find((place) => place.id === id) ?? found, home);
  const chain = chainOf(places, here.id);
  if (chain.length !== trail.length || chain.some((place, at) => place.id !== trail[at]))
    setTrail(chain.map((place) => place.id));
  const inside = (id: string) => !!moving && chainOf(places, id).some((place) => place.id === moving.id);

  function refusal(): string | null {
    if (!moving) return null;
    if (inside(here.id)) return t("picker.insideItself");
    if (chain.length + heightOf(places, moving.id) > pathLimit) return t("places.noteTooDeep");
    if (childrenOf(places, here.id).some((place) => place.id !== moving.id && sameName(place.name, moving.name)))
      return t("picker.nameTaken", { parent: here.name, name: moving.name });
    return null;
  }
  const refused = refusal();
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
    onChoose();
    say(
      t("picker.chosenSaid", {
        path: chainOf(places, id)
          .map((place) => place.name)
          .join(separator),
      }),
    );
  }

  const term = query.trim();
  const found = term ? places.filter((place) => matches(place.name, term)) : childrenOf(places, here.id);

  return (
    <div ref={root} className={styles.picker}>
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
                {term || inside(place.id) ? (
                  <span className={styles.sub}>
                    {term
                      ? chainOf(places, place.id)
                          .map((step) => step.name)
                          .join(separator)
                      : t("picker.cannotMoveHere")}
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
      <div className={styles.foot}>
        <p className={styles.chosen}>
          {t("picker.chosen")} <b>{chain.map((place) => place.name).join(separator)}</b>
        </p>
        <div role="status" aria-live="polite">
          {note ? <p className={styles.note}>{note}</p> : null}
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
            {confirmLabel ?? t("picker.moveHere")}
          </Button>
        </div>
      </div>
      {region}
    </div>
  );
}
