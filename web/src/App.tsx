import { lazy, Suspense, useEffect, useRef } from "react";
import { Navigate, Route, Routes, useLocation, useParams } from "react-router";
import { ButtonLink } from "./components/Button/Button";
import { Heading, Label, Logo } from "./components/Type/Type";
import { AppShell } from "./shell/AppShell";
import { Placeholder } from "./shell/Placeholder";

/**
 * The component sheet is a development tool: it exists only under the dev server, loaded on demand,
 * and is left out of the production build and router.
 */
const ComponentsPage = import.meta.env.DEV ? lazy(() => import("./screens/Components/ComponentsPage")) : null;
import styles from "./App.module.css";

function Editor() {
  const { taskId } = useParams();
  return (
    <>
      <div className={styles.back}>
        <ButtonLink to="/tasks" variant="quiet" size="sm">
          <span aria-hidden="true">◄</span> Back
        </ButtonLink>
      </div>
      <Placeholder title={taskId ? "Task editor" : "New task"} showAdd={false} look="h1" />
    </>
  );
}

function SignIn() {
  return (
    <main className={styles.signin}>
      <Logo />
      <Label as="p" tint="yellow">
        Placeholder
      </Label>
      <Heading look="mega">Sign in</Heading>
      <p className={styles.signinText}>The sign-in form is not built yet.</p>
    </main>
  );
}

/**
 * On every route change: the document title follows the page heading and keyboard focus moves to it,
 * so screen reader and keyboard users learn that the screen changed. Not on the first load.
 */
function RouteChange() {
  const { pathname } = useLocation();
  const shown = useRef<string | null>(null);
  useEffect(() => {
    const heading = document.querySelector<HTMLElement>("main h1");
    document.title = heading?.textContent ? `${heading.textContent} · Homeganizr` : "Homeganizr";
    const changed = shown.current !== null && shown.current !== pathname;
    shown.current = pathname;
    if (!changed) return; // the first load (and React's development re-run of this effect) keeps focus where it is
    if (heading) {
      heading.tabIndex = -1;
      heading.focus({ preventScroll: false });
    }
  }, [pathname]);
  return null;
}

export function App() {
  return (
    <>
      <RouteChange />
      <Routes>
      <Route path="/" element={<Navigate to="/now" replace />} />
      <Route path="/signin" element={<SignIn />} />
      {ComponentsPage ? (
        <Route
          path="/components"
          element={
            <Suspense fallback={null}>
              <ComponentsPage />
            </Suspense>
          }
        />
      ) : null}
      <Route element={<AppShell />}>
        <Route path="/now" element={<Placeholder title="Now" sub="Today's jobs around the house, plus anything still open." />} />
        <Route path="/upcoming" element={<Placeholder title="Upcoming" sub="What is planned for the days ahead." />} />
        <Route path="/tasks" element={<Placeholder title="All tasks" sub="Every task in the house." />} />
        <Route path="/tasks/new" element={<Editor />} />
        <Route path="/tasks/:taskId" element={<Editor />} />
        <Route path="/house" element={<Placeholder title="House" sub="Members and rooms." showAdd={false} />} />
        <Route path="*" element={<Navigate to="/now" replace />} />
      </Route>
      </Routes>
    </>
  );
}
