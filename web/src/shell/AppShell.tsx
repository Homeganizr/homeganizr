import { NavLink, Link, Outlet, useMatch } from "react-router";
import { ButtonLink } from "../components/Button/Button";
import { Logo } from "../components/Type/Type";
import { Health } from "../Health";
import { Icon } from "./icons";
import styles from "./AppShell.module.css";

/**
 * The app frame. Computer (from 1000px): a left rail with Now, Upcoming, All tasks and House;
 * "Add task" sits in each page header. Phone: a bottom bar with Now, Upcoming, All tasks and a magenta Add key;
 * House sits in the top bar.
 */
export function AppShell() {
  const onHouse = useMatch("/house") !== null;
  const onNewTask = useMatch("/tasks/new") !== null;
  const onTask = useMatch("/tasks/:taskId") !== null;
  const inEditor = onNewTask || onTask;
  const cls = [styles.app, inEditor && styles.editor].filter(Boolean).join(" ");

  return (
    <div className={cls}>
      <header className={styles.rail}>
        <Link to="/now" className={styles.railLogo} aria-label="Homeganizr, Now">
          <Logo />
        </Link>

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

      <main className={styles.main}>
        <Outlet />
        <footer className={styles.footer}>
          <Health />
        </footer>
      </main>
    </div>
  );
}
