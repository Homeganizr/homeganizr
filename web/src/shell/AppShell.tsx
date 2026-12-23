import { useRef, type MouseEvent } from "react";
import { useTranslation } from "react-i18next";
import { NavLink, Link, Outlet, useMatch, useSearchParams } from "react-router";
import { pathWithFilter } from "../filters/filter";
import { useEditorLinkState } from "../tasks/backTarget";
import { ButtonLink } from "../components/Button/Button";
import { Logo } from "../components/Type/Type";
import { useMe, useSignOut } from "../session/queries";
import { Icon } from "./icons";
import { NewVersion } from "./NewVersion";
import { PictureNote } from "./PictureNote";
import { SignOutNote } from "./SignOutNote";
import styles from "./AppShell.module.css";

/**
 * The app frame. The document order is the tab order: skip link, top bar (logo and, on the phone, House),
 * the page, then the navigation keys, which sit at the bottom of the phone and in the left rail on the computer.
 * Computer (from 1000px): a left rail with Now, Upcoming, All tasks, Things and House;
 * "Add task" sits in each page header. Phone: a bottom bar with Now, Upcoming, All tasks, Things and a magenta Add key;
 * House sits in the top bar.
 */
export function AppShell() {
  const { t } = useTranslation();
  const editorLink = useEditorLinkState();
  const onHouse = useMatch("/house") !== null;
  const onNewTask = useMatch("/tasks/new") !== null;
  const onTask = useMatch("/tasks/:taskId") !== null;
  const onItem = useMatch("/things/items/:itemId") !== null;
  const inEditor = onNewTask || onTask || onItem;
  // Who and Room follow the member between Now, Upcoming and All tasks (and nowhere else: not All tasks' Find and Sort).
  const [params] = useSearchParams();
  const onNow = useMatch({ path: "/now", caseSensitive: false, end: true }) !== null;
  const onUpcoming = useMatch({ path: "/upcoming", caseSensitive: false, end: true }) !== null;
  const onTasks = useMatch({ path: "/tasks", caseSensitive: false, end: true }) !== null;
  const carry = (path: string) => (onNow || onUpcoming || onTasks ? pathWithFilter(path, params) : path);
  const cls = [styles.app, inEditor && styles.editor].filter(Boolean).join(" ");

  const member = useMe().data?.member;
  const signOut = useSignOut();

  const main = useRef<HTMLElement>(null);
  function skip(e: MouseEvent) {
    e.preventDefault();
    main.current?.focus();
  }

  return (
    <div className={cls}>
      <a href="#main" className={styles.skip} onClick={skip}>
        {t("shell.skipLink")}
      </a>
      <header className={styles.rail}>
        <Link to={carry("/now")} className={styles.railLogo} aria-label={t("shell.logoLink")}>
          <Logo />
        </Link>

        <div className={styles.railEnd}>
          <ButtonLink
            to="/house"
            variant="quiet"
            size="sm"
            className={styles.railHouse}
            aria-current={onHouse ? "page" : undefined}
          >
            <Icon name="house" />
            {t("shell.nav.house")}
          </ButtonLink>
        </div>
        {member ? (
          <div className={styles.who}>
            <span className={styles.avatar} data-colour={member.colour} aria-hidden="true">
              {Array.from(member.name)[0]?.toUpperCase()}
            </span>
            <span className={styles.whoText}>
              <b title={member.name}>{member.name}</b>
              <button
                type="button"
                className={styles.signout}
                aria-disabled={signOut.isPending || undefined}
                onClick={() => {
                  if (!signOut.isPending) signOut.mutate();
                }}
              >
                {t("shell.signOut")}
              </button>
            </span>
            <span className="sr-only">{t("shell.signedInAs", { name: member.name })}</span>
          </div>
        ) : null}
        <div className={styles.floor} aria-hidden="true" />
      </header>

      <main id="main" ref={main} tabIndex={-1} className={styles.main}>
        <NewVersion />
        <SignOutNote />
        <PictureNote />
        <Outlet />
      </main>

      <nav className={styles.nav} aria-label={t("shell.nav.label")}>
        <NavLink to={carry("/now")} className={styles.item}>
          <Icon name="now" />
          {t("shell.nav.now")}
        </NavLink>
        <NavLink to={carry("/upcoming")} className={styles.item}>
          <Icon name="upcoming" />
          {t("shell.nav.upcoming")}
        </NavLink>
        <NavLink to={carry("/tasks")} end className={styles.item}>
          <Icon name="tasks" />
          {t("shell.nav.tasks")}
        </NavLink>
        <NavLink to="/things" className={styles.item}>
          <Icon name="things" />
          {t("shell.nav.things")}
        </NavLink>
        <NavLink to="/house" className={[styles.item, styles.houseItem].join(" ")}>
          <Icon name="house" />
          {t("shell.nav.house")}
        </NavLink>
        <Link to="/tasks/new" state={editorLink} className={[styles.item, styles.addItem].join(" ")}>
          <Icon name="add" />
          <span aria-hidden="true">{t("shell.nav.add")}</span>
          <span className="sr-only">{t("shell.addTask")}</span>
        </Link>
      </nav>
    </div>
  );
}
