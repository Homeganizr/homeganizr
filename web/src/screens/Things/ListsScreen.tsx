import { useEffect, useLayoutEffect, useRef, useState, type ReactNode } from "react";
import { useTranslation } from "react-i18next";
import { Link, useSearchParams } from "react-router";
import { useQuery } from "@tanstack/react-query";
import type { components } from "../../api/gen/schema";
import { Button, ButtonLink } from "../../components/Button/Button";
import { EmptyState } from "../../components/EmptyState/EmptyState";
import { useFormat } from "../../i18n/format";
import { useCounting } from "../../items/counting";
import { expiryText, householdToday } from "../../items/expiry";
import { expiringQuery, lowQuery } from "../../items/queries";
import { useSingleShot } from "../../lib/useSingleShot";
import { pathText } from "../../places/tree";
import { useMe } from "../../session/queries";
import { iconPaths } from "../../shell/icons";
import { PageHead } from "../../shell/PageHead";
import { useAnnouncer } from "../House/useAnnouncer";
import { CountNote } from "./CountNote";
import { ListKeys, type ListTab } from "./ListKeys";
import { QuantityKeys } from "./QuantityKeys";
import { useKeptFocus } from "./useKeptFocus";
import items from "./Items.module.css";
import styles from "./Lists.module.css";
import { Thumb } from "./Thumb";

type LocatedItem = components["schemas"]["LocatedItem"];

/** How long the keys of the rows ignore presses after a row left: a second tap would hit the row that moved up. */
const settleMs = 600;
/** How often an open page looks whether the household's day has changed. */
const dayCheckMs = 30_000;

/** What expires soon and what is running low, anywhere in the home. Which one is shown is in the address. */
export function ListsScreen() {
  const { t } = useTranslation();
  const [params] = useSearchParams();
  const tab: ListTab = params.get("tab") === "low" ? "low" : "expiring";
  const currentTab = useRef<HTMLAnchorElement>(null);
  const toTab = () => currentTab.current?.focus();
  return (
    <>
      <div className={styles.back}>
        <ButtonLink to="/things" size="sm">
          <span aria-hidden="true">◄</span> {t("shell.nav.things")}
        </ButtonLink>
      </div>
      <PageHead
        eyebrow={t("lists.eyebrow")}
        title={tab === "low" ? t("lists.low") : t("lists.expiring")}
        sub={tab === "low" ? t("lists.lowSub") : t("lists.expiringSub")}
        showAdd={false}
        look="h1"
      />
      <ListKeys current={tab} currentRef={currentTab} />
      <div className={styles.list}>{tab === "low" ? <Low fallback={toTab} /> : <Expiring fallback={toTab} />}</div>
    </>
  );
}

function Expiring({ fallback }: { fallback: () => void }) {
  const { t } = useTranslation();
  const format = useFormat();
  const query = useQuery(expiringQuery());
  const today = query.data?.today ?? "";
  const timeZone = useMe().data?.household.time_zone;
  const { refetch } = query;
  // What expires soon depends on the household's day, and nothing is sent when it changes.
  useEffect(() => {
    if (!today || !timeZone) return;
    const timer = setInterval(() => {
      if (householdToday(timeZone) !== today) void refetch();
    }, dayCheckMs);
    return () => clearInterval(timer);
  }, [today, timeZone, refetch]);
  return (
    <List
      query={query}
      empty={{ title: t("lists.expiringEmptyTitle"), text: t("lists.expiringEmptyText") }}
      fallback={fallback}
      line={(item) => (
        <>
          {item.expires_on ? <b className={styles.line}>{expiryText(t, format, item.expires_on, today)}</b> : null}
          {item.quantity !== undefined ? (
            <span className={items.sub}>{t("lists.quantity", { quantity: format.number(item.quantity) })}</span>
          ) : null}
        </>
      )}
    />
  );
}

function Low({ fallback }: { fallback: () => void }) {
  const { t } = useTranslation();
  const format = useFormat();
  const query = useQuery(lowQuery());
  const counting = useCounting();
  const { say, region } = useAnnouncer();
  const leftAt = useRef(0);
  return (
    <>
      <List
        query={query}
        empty={{ title: t("lists.lowEmptyTitle"), text: t("lists.lowEmptyText") }}
        fallback={fallback}
        say={say}
        onLeave={() => {
          leftAt.current = Date.now();
        }}
        line={(item) => (
          <b className={styles.line}>
            {t("lists.lowLine", {
              quantity: format.number(counting.shown(item, query.data) ?? 0),
              minimum: format.number(item.minimum ?? 0),
            })}
          </b>
        )}
        keys={(item) => (
          <QuantityKeys
            item={item}
            data={query.data}
            counting={counting}
            say={say}
            ignore={() => Date.now() - leftAt.current < settleMs}
          />
        )}
      />
      <CountNote counting={counting} />
      {region}
    </>
  );
}

type ListProps = {
  query: {
    data?: { items: LocatedItem[]; more: boolean };
    isPending: boolean;
    isError: boolean;
    isStale: boolean;
    isFetchedAfterMount: boolean;
    refetch: () => Promise<unknown>;
  };
  empty: { title: string; text: string };
  /** Where the keyboard goes when the last row leaves. */
  fallback: () => void;
  /** Told of each row that leaves the list while it is on screen. */
  say?: (text: string) => void;
  /** Called as rows leave, before the next press can land. */
  onLeave?: () => void;
  line: (item: LocatedItem) => ReactNode;
  keys?: (item: LocatedItem) => ReactNode;
};

function List({ query, empty, fallback, say, onLeave, line, keys }: ListProps) {
  const { t } = useTranslation();
  const once = useSingleShot();
  const list = query.data;
  const focus = useKeptFocus(list?.items.map((item) => item.id) ?? [], fallback, "name");

  // A list kept from an earlier visit and out of date: what it lost meanwhile is not news when it is read again.
  const [outOfDate] = useState(() => !!query.data && query.isStale);
  const fresh = useRef(!outOfDate);
  const before = useRef<LocatedItem[]>([]);
  useLayoutEffect(() => {
    if (!list) return;
    const gone = before.current.filter((was) => !list.items.some((item) => item.id === was.id));
    before.current = list.items;
    if (gone.length > 0) {
      onLeave?.();
      if (fresh.current) say?.(gone.map((item) => t("lists.left", { name: item.name })).join(" "));
    }
    if (query.isFetchedAfterMount) fresh.current = true;
  }, [list, query.isFetchedAfterMount, onLeave, say, t]);

  return (
    <>
      {query.isPending ? <p className={items.dim}>{t("items.loading")}</p> : null}
      {query.isError && !list ? (
        <EmptyState
          iconPath={iconPaths.things.d}
          iconEvenOdd
          title={t("items.loadFailed")}
          action={
            <Button size="sm" onClick={() => void once(async () => void (await query.refetch()))}>
              {t("items.retry")}
            </Button>
          }
        />
      ) : null}
      <div {...focus}>
        <ul className={items.rows}>
          {list?.items.map((item) => (
            <li key={item.id} className={items.row} data-place-id={item.id}>
              <Thumb picture={item.picture} />
              <span className={items.main}>
                <Link to={`/things/${item.place_id}?mark=${item.id}`} className={items.name} data-place-key="name">
                  {item.name}
                </Link>
                {line(item)}
                <span className={items.sub}>{pathText(item.path)}</span>
              </span>
              {keys?.(item)}
            </li>
          ))}
        </ul>
      </div>
      {list?.items.length === 0 ? (
        <EmptyState title={empty.title} iconPath={iconPaths.things.d} iconEvenOdd>
          {empty.text}
        </EmptyState>
      ) : null}
      {list?.more ? <p className={items.note}>{t("lists.more")}</p> : null}
    </>
  );
}
