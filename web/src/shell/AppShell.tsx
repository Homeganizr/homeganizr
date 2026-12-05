import { useRef, type MouseEvent } from "react";
import { NavLink, Link, Outlet, useMatch } from "react-router";
import { ButtonLink } from "../components/Button/Button";
import { Logo } from "../components/Type/Type";
import { Icon } from "./icons";
import styles from "./AppShell.module.css";

/**
 * The app frame. The document order is the tab order: skip link, top bar (logo and, on the phone, House),
 * the page, then the navigation keys, which sit at the bottom of the phone and in the left rail on the computer.
 * Computer (from 1000px): a left rail with Now, Upcoming, All tasks and House;
 * "Add task" sits in each page header. Phone: a bottom bar with Now, Upcoming, All tasks and a magenta Add key;
 * House sits in the top bar.
 */
export function AppShell() {
  const onHouse = useMatch("/house") !== null;
  const onNewTask = useMatch("/tasks/new") !== null;
  const onTask = useMatch("/tasks/:taskId") !== null;
  const inEditor = onNewTask || onTask;
  const cls = [styles.app, inEditor && styles.editor].filter(Boolean).join(" ");

  const main = useRef<HTMLElement>(null);
  function skip(e: MouseEvent) {
    e.preventDefault();
    main.current?.focus();
  }

  return (
    <div className={cls}>
      <a href="#main" className={styles.skip} onClick={skip}>
        Skip to content
      </a>
      <header className={styles.rail}>
        <Link to="/now" className={styles.railLogo} aria-label="Homeganizr, Now">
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
            House
          </ButtonLink>
        </div>
        <div className={styles.floor} aria-hidden="true" />
      </header>

      <main id="main" ref={main} tabIndex={-1} className={styles.main}>
        <Outlet />
      </main>

      <nav className={styles.nav} aria-label="Main">
        <NavLink to="/now" className={styles.item}>
          <Icon name="now" />
          Now
        </NavLink>
        <NavLink to="/upcoming" className={styles.item}>
          <Icon name="upcoming" />
          Upcoming
        </NavLink>
        <NavLink to="/tasks" end className={styles.item}>
          <Icon name="tasks" />
          All tasks
        </NavLink>
        <NavLink to="/house" className={[styles.item, styles.houseItem].join(" ")}>
          <Icon name="house" />
          House
        </NavLink>
        <Link to="/tasks/new" className={[styles.item, styles.addItem].join(" ")}>
          <Icon name="add" />
          <span>
            Add<span className="sr-only"> task</span>
          </span>
        </Link>
      </nav>
    </div>
  );
}
