import { useEffect, useId, useRef } from "react";
import { useTranslation } from "react-i18next";
import { Link } from "react-router";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { Button, ButtonLink } from "../../components/Button/Button";
import { EmptyState } from "../../components/EmptyState/EmptyState";
import { SectionHeader } from "../../components/SectionHeader/SectionHeader";
import { useFormat } from "../../i18n/format";
import { useCounting } from "../../items/counting";
import { expiryText, householdToday } from "../../items/expiry";
import { itemsQuery, wantedOf, type ItemRow } from "../../items/queries";
import { useSingleShot } from "../../lib/useSingleShot";
import { useMe } from "../../session/queries";
import { iconPaths } from "../../shell/icons";
import { CountNote } from "./CountNote";
import { QuantityKeys } from "./QuantityKeys";
import { Thumb } from "./Thumb";
import { useKeptFocus } from "./useKeptFocus";
import styles from "./Items.module.css";

type Props = {
  placeId: string;
  title: string;
  note?: string;
  empty: { title: string; text: string };
  /** The item to mark: the one a search result or a save led to. */
  mark: string | null;
  say: (text: string) => void;
  /** The "Add item" key is in the page head on the computer. */
  addOnPhoneOnly?: boolean;
};

/** The items kept in one place, each counted from its row. */
export function ItemsSection({ placeId, title, note, empty, mark, say, addOnPhoneOnly }: Props) {
  const { t } = useTranslation();
  const format = useFormat();
  const timeZone = useMe().data?.household.time_zone ?? "UTC";
  const queryClient = useQueryClient();
  // Read before the query runs: the read goes on to the marked item.
  wantedOf(queryClient, placeId).mark = mark;
  const items = useQuery(itemsQuery(placeId));
  const counting = useCounting();
  const once = useSingleShot();
  const headingId = useId();
  const addKey = useRef<HTMLAnchorElement>(null);
  const list = items.data;
  const rows = list?.items;
  const focus = useKeptFocus(rows?.map((item) => item.id) ?? [], () => addKey.current?.focus());

  // A list already read when the mark arrives may stop short of it: it is read again, further.
  const short = !!mark && !!list?.more && list.mark !== mark && !list.items.some((item) => item.id === mark);
  const { refetch, isFetching } = items;
  useEffect(() => {
    if (short) void refetch();
  }, [short, mark, refetch]);

  // "Show more". When it was the last page, its key goes: the keyboard moves to the first of what came.
  const shownBefore = useRef<number | null>(null);
  const loadingMore = isFetching && !!list && wantedOf(queryClient, placeId).pages > list.pages;
  function showMore() {
    void once(async () => {
      if (!list) return;
      shownBefore.current = list.items.length;
      wantedOf(queryClient, placeId).pages = list.pages + 1;
      await refetch();
    });
  }
  useEffect(() => {
    const before = shownBefore.current;
    if (before === null || !list || list.items.length <= before) return;
    shownBefore.current = null;
    // Only when the keyboard was left with nowhere to be: never away from where the member has gone since.
    if (list.more || document.activeElement !== document.body) return;
    const id = list.items[before]!.id;
    focus.ref.current?.querySelector<HTMLElement>(`[data-place-id="${id}"] a`)?.focus();
  }, [list, focus.ref]);

  // The marked item is brought into view and takes the keyboard, once.
  const marked = useRef<HTMLAnchorElement>(null);
  const shownMark = useRef<string | null>(null);
  const hasMarked = !!mark && !!rows?.some((item) => item.id === mark);
  useEffect(() => {
    if (!hasMarked || shownMark.current === mark) return;
    shownMark.current = mark;
    marked.current?.scrollIntoView?.({ block: "center" });
    marked.current?.focus({ preventScroll: true });
  }, [hasMarked, mark]);

  const today = householdToday(timeZone);

  function details(item: ItemRow) {
    const parts: string[] = [];
    if (item.expires_on) parts.push(expiryText(t, format, item.expires_on, today));
    if (item.minimum !== undefined) parts.push(t("items.keepAtLeast", { quantity: format.number(item.minimum) }));
    return parts.join(" · ");
  }

  return (
    <section className={styles.section} aria-labelledby={headingId}>
      <SectionHeader id={headingId} title={title} note={note} />
      {items.isPending ? <p className={styles.dim}>{t("items.loading")}</p> : null}
      {items.isError && !list ? (
        <EmptyState
          iconPath={iconPaths.things.d}
          iconEvenOdd
          title={t("items.loadFailed")}
          action={
            <Button size="sm" onClick={() => void once(async () => void (await items.refetch()))}>
              {t("items.retry")}
            </Button>
          }
        />
      ) : null}
      <div {...focus}>
        <ul className={styles.rows}>
          {rows?.map((item) => {
            const sub = details(item);
            return (
              <li
                key={item.id}
                className={item.id === mark ? `${styles.row} ${styles.marked}` : styles.row}
                data-place-id={item.id}
              >
                <Thumb picture={item.picture} />
                <span className={styles.main}>
                  <Link
                    ref={item.id === mark ? marked : undefined}
                    to={`/things/items/${item.id}`}
                    className={styles.name}
                    data-place-key="name"
                  >
                    {item.name}
                  </Link>
                  {sub ? <span className={styles.sub}>{sub}</span> : null}
                  {item.id === mark ? <span className="sr-only">{t("items.marked")}</span> : null}
                </span>
                <QuantityKeys item={item} data={list} counting={counting} say={say} />
              </li>
            );
          })}
        </ul>
      </div>
      {rows?.length === 0 ? (
        <EmptyState title={empty.title} iconPath={iconPaths.things.d} iconEvenOdd>
          {empty.text}
        </EmptyState>
      ) : null}
      {list?.more ? (
        <div className={styles.more}>
          <Button size="sm" onClick={showMore} aria-disabled={loadingMore || undefined}>
            {t("items.showMore")}
          </Button>
        </div>
      ) : null}
      <div role="status" aria-live="polite">
        {items.isError && list?.more && wantedOf(queryClient, placeId).pages > list.pages ? (
          <p className={styles.note}>{t("items.moreFailed")}</p>
        ) : null}
      </div>
      <CountNote counting={counting} />
      {list ? (
        <div className={addOnPhoneOnly ? `${styles.add} ${styles.phoneOnly}` : styles.add}>
          <ButtonLink ref={addKey} to={`/things/items/new?place=${placeId}`} variant="primary">
            {t("items.addKey")}
          </ButtonLink>
        </div>
      ) : null}
    </section>
  );
}
