import { useId, useRef, useState, type ReactNode } from "react";
import { useTranslation } from "react-i18next";
import { Link, useLocation, useNavigationType, useSearchParams } from "react-router";
import { useQuery } from "@tanstack/react-query";
import { ServerMessage } from "../../api/serverMessage";
import { Button } from "../../components/Button/Button";
import { EmptyState } from "../../components/EmptyState/EmptyState";
import { SectionHeader } from "../../components/SectionHeader/SectionHeader";
import { TextInput } from "../../components/TextInput/TextInput";
import { searchLimit, searchQuery, type SearchResults } from "../../items/queries";
import { useDebounced } from "../../lib/useDebounced";
import { useSingleShot } from "../../lib/useSingleShot";
import { pathText } from "../../places/tree";
import { iconPaths } from "../../shell/icons";
import { Thumb } from "./Thumb";
import items from "./Items.module.css";
import styles from "./Find.module.css";

/** How long typing must stop before the search is sent (the server limits searches). */
export const searchQuietMs = 300;
const searchPath = "M2 2h8v2H4v6H2zM4 10h6v2H4zM10 4h2v6h-2zM12 12h2v2h-2zM10 10h2v2h-2z";

/** The Find field and, while it holds something, the results in the place of `children`. The search is in the address. */
export function Find({ children }: { children: ReactNode }) {
  const { t } = useTranslation();
  const [params, setParams] = useSearchParams();
  // The field keeps its own text: the address is written in a transition, and a field that waited for it would move the
  // caret to the end. The text follows the address only when it changes from elsewhere (Back, a link).
  const address = params.get("q") ?? "";
  const { key } = useLocation();
  const arrival = useNavigationType();
  const [typed, setTyped] = useState(address);
  const [seen, setSeen] = useState(key);
  if (key !== seen) {
    setSeen(key);
    if (arrival !== "REPLACE") setTyped(address);
  }
  const term = typed.trim().slice(0, searchLimit);
  const settled = useDebounced(term, searchQuietMs);
  const search = useQuery(searchQuery(term === "" ? "" : settled));
  const headingId = useId();
  const once = useSingleShot();
  const form = useRef<HTMLFormElement>(null);

  function set(value: string) {
    setTyped(value);
    setParams(
      (before) => {
        const next = new URLSearchParams(before);
        if (value) next.set("q", value);
        else next.delete("q");
        return next;
      },
      { replace: true },
    );
  }

  function clear() {
    set("");
    form.current?.querySelector("input")?.focus();
  }

  /** The results on screen answer what is typed now. */
  const current = term === settled && !search.isPlaceholderData;
  const found = settled ? search.data : undefined;
  const limited = search.error instanceof ServerMessage && search.error.status === 429;

  return (
    <>
      <form ref={form} className={styles.form} role="search" onSubmit={(event) => event.preventDefault()}>
        <div className={styles.field}>
          <svg className={styles.icon} viewBox="0 0 16 16" aria-hidden="true">
            <path d={searchPath} />
          </svg>
          <TextInput
            type="search"
            label={t("find.label")}
            pixelLabel
            placeholder={t("find.placeholder")}
            autoComplete="off"
            maxLength={searchLimit}
            value={typed}
            onChange={(event) => set(event.target.value)}
            onKeyDown={(event) => {
              if (event.key !== "Escape" || typed === "") return;
              event.preventDefault();
              set("");
            }}
          />
        </div>
      </form>
      {term ? (
        <section className={styles.results} aria-labelledby={headingId}>
          <SectionHeader id={headingId} title={t("find.heading")} />
          {/* Out of the layout while it only speaks: it would take a gap of its own. */}
          <div
            className={search.isError || !current || !found ? undefined : "sr-only"}
            role="status"
            aria-live="polite"
          >
            {search.isError ? (
              <p className={items.note}>{limited ? t("find.limited") : t("find.failed")}</p>
            ) : !current || !found ? (
              <p className={items.dim}>{t("find.searching")}</p>
            ) : (
              <p className="sr-only">{t("find.count", { count: found.results.length })}</p>
            )}
          </div>
          {search.isError ? (
            <Button size="sm" onClick={() => void once(async () => void (await search.refetch()))}>
              {t("find.retry")}
            </Button>
          ) : null}
          {found && !search.isError ? <Results found={found} /> : null}
          {current && found?.results.length === 0 ? (
            <EmptyState
              iconPath={iconPaths.things.d}
              iconEvenOdd
              title={t("find.emptyTitle")}
              action={
                <Button
                  size="sm"
                  onClick={() => {
                    clear();
                  }}
                >
                  {t("find.clear")}
                </Button>
              }
            >
              {t("find.emptyText")}
            </EmptyState>
          ) : null}
          {current && found?.more ? <p className={items.note}>{t("find.more")}</p> : null}
        </section>
      ) : null}
      <div className={styles.browse} hidden={!!term}>
        {children}
      </div>
    </>
  );
}

function Results({ found }: { found: SearchResults }) {
  const { t } = useTranslation();
  return (
    <ul className={items.rows}>
      {found.results.map((result) => {
        const place = result.path.at(-1)!;
        return (
          <li key={`${result.kind}-${result.id}`} className={items.row}>
            {result.kind === "item" ? <Thumb picture={result.picture} /> : null}
            <span className={items.main}>
              <span>
                <Link
                  to={result.kind === "item" ? `/things/${place.id}?mark=${result.id}` : `/things/${result.id}`}
                  className={items.name}
                >
                  {result.name}
                </Link>
                {result.kind === "place" ? <span className={styles.tag}>{t("find.placeTag")}</span> : null}
              </span>
              <span className={items.sub}>{pathText(result.path)}</span>
            </span>
          </li>
        );
      })}
    </ul>
  );
}
