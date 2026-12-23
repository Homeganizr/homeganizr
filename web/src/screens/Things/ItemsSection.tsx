import { useEffect, useId, useRef, type KeyboardEvent } from "react";
import { useTranslation } from "react-i18next";
import { Link } from "react-router";
import { useQuery } from "@tanstack/react-query";
import { Button, ButtonLink, ButtonPlus } from "../../components/Button/Button";
import { EmptyState } from "../../components/EmptyState/EmptyState";
import { SectionHeader } from "../../components/SectionHeader/SectionHeader";
import { useFormat } from "../../i18n/format";
import { useCounting, type CountProblem } from "../../items/counting";
import { householdToday } from "../../items/expiry";
import { itemsQuery, type ItemRow } from "../../items/queries";
import { useSingleShot } from "../../lib/useSingleShot";
import { useMe } from "../../session/queries";
import { useKeptFocus } from "./useKeptFocus";
import styles from "./Items.module.css";

const minusSign = "−";
const plusSign = "+";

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
  const items = useQuery(itemsQuery(placeId));
  const counting = useCounting();
  const once = useSingleShot();
  const headingId = useId();
  const addKey = useRef<HTMLAnchorElement>(null);
  const list = items.data;
  const focus = useKeptFocus(list?.map((item) => item.id) ?? [], () => addKey.current?.focus());

  // The marked item is brought into view and takes the keyboard, once.
  const marked = useRef<HTMLAnchorElement>(null);
  const shownMark = useRef<string | null>(null);
  const hasMarked = !!mark && !!list?.some((item) => item.id === mark);
  useEffect(() => {
    if (!hasMarked || shownMark.current === mark) return;
    shownMark.current = mark;
    marked.current?.scrollIntoView?.({ block: "center" });
    marked.current?.focus({ preventScroll: true });
  }, [hasMarked, mark]);

  // A note about a count is for whoever saw it: leaving drops it.
  const dismiss = useRef(counting.dismissProblem);
  useEffect(() => {
    dismiss.current = counting.dismissProblem;
  });
  const seen = useRef(false);
  useEffect(() => {
    if (counting.problem) seen.current = true;
  }, [counting.problem]);
  useEffect(
    () => () => {
      if (seen.current) dismiss.current();
    },
    [],
  );

  function sentence(problem: CountProblem) {
    const name = problem.name;
    const texts = {
      range: t("items.countRange", { name }),
      none: t("items.countNone", { name }),
      gone: t("items.countGone", { name }),
      failed: t("items.countFailed", { name }),
    };
    return texts[problem.reason];
  }

  const today = householdToday(timeZone);

  function details(item: ItemRow) {
    const parts: string[] = [];
    if (item.expires_on) {
      const date = format.shortDay(item.expires_on, today);
      parts.push(
        item.expires_on < today
          ? t("items.expired", { date })
          : item.expires_on === today
            ? t("items.expiresToday", { date })
            : t("items.expires", { date }),
      );
    }
    if (item.minimum !== undefined) parts.push(t("items.keepAtLeast", { quantity: format.number(item.minimum) }));
    return parts.join(" · ");
  }

  function quantityKeys(item: ItemRow) {
    const quantity = counting.shown(item, list);
    if (quantity === undefined) return null;
    const key = (delta: 1 | -1, label: string, sign: string) => (
      <Button
        size="sm"
        className={styles.key}
        aria-label={label}
        aria-disabled={(delta < 0 ? quantity <= 0 : quantity >= 9999) || undefined}
        data-place-key={delta < 0 ? "minus" : "plus"}
        onClick={() => {
          const next = counting.press(item, list, delta);
          if (next !== undefined) say(t("items.counted", { name: item.name, quantity: format.number(next) }));
        }}
        onKeyDown={(event: KeyboardEvent) => {
          if (event.repeat && (event.key === "Enter" || event.key === " ")) counting.hold(item.id, true);
        }}
        onKeyUp={() => counting.hold(item.id, false)}
        onBlur={() => counting.hold(item.id, false)}
      >
        {sign}
      </Button>
    );
    return (
      <span className={styles.quantity} role="group" aria-label={t("items.quantityOf", { name: item.name })}>
        {key(-1, t("items.fewer", { name: item.name }), minusSign)}
        <span className={styles.number}>{format.number(quantity)}</span>
        {key(1, t("items.more", { name: item.name }), plusSign)}
      </span>
    );
  }

  return (
    <section className={styles.section} aria-labelledby={headingId}>
      <SectionHeader id={headingId} title={title} note={note} />
      {items.isPending ? <p className={styles.dim}>{t("items.loading")}</p> : null}
      {items.isError && !list ? (
        <EmptyState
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
          {list?.map((item) => {
            const sub = details(item);
            return (
              <li
                key={item.id}
                className={item.id === mark ? `${styles.row} ${styles.marked}` : styles.row}
                data-place-id={item.id}
              >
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
                {quantityKeys(item)}
              </li>
            );
          })}
        </ul>
      </div>
      {list?.length === 0 ? <EmptyState title={empty.title}>{empty.text}</EmptyState> : null}
      <div role="status" aria-live="polite">
        {counting.problem ? <p className={styles.note}>{sentence(counting.problem)}</p> : null}
      </div>
      {list ? (
        <div className={addOnPhoneOnly ? `${styles.add} ${styles.phoneOnly}` : styles.add}>
          <ButtonLink ref={addKey} to={`/things/items/new?place=${placeId}`} variant="primary">
            <ButtonPlus /> {t("items.addKey")}
          </ButtonLink>
        </div>
      ) : null}
    </section>
  );
}
