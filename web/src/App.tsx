import { lazy, Suspense, useEffect, useRef } from "react";
import { useTranslation } from "react-i18next";
import { Navigate, Route, Routes, useLocation, useParams } from "react-router";
import { ButtonLink } from "./components/Button/Button";
import { Heading, Label, Logo } from "./components/Type/Type";
import { HouseScreen } from "./screens/House/HouseScreen";
import { AppShell } from "./shell/AppShell";
import { LanguageControl } from "./shell/LanguageControl";
import { Placeholder } from "./shell/Placeholder";

/**
 * The component sheet is a development tool: it exists only under the dev server, loaded on demand,
 * and is left out of the production build and router.
 */
const ComponentsPage = import.meta.env.DEV ? lazy(() => import("./screens/Components/ComponentsPage")) : null;
import styles from "./App.module.css";

function Editor() {
  const { t } = useTranslation();
  const { taskId } = useParams();
  return (
    <>
      <div className={styles.back}>
        <ButtonLink to="/tasks" variant="quiet" size="sm">
          <span aria-hidden="true">◄</span> {t("screens.editor.back")}
        </ButtonLink>
      </div>
      <Placeholder title={taskId ? t("screens.editor.editTitle") : t("screens.editor.newTitle")} showAdd={false} look="h1" />
    </>
  );
}

function SignIn() {
  const { t } = useTranslation();
  return (
    <main className={styles.signin}>
      <Logo />
      <Label as="p" tint="yellow">
        {t("placeholder.eyebrow")}
      </Label>
      <Heading look="mega">{t("screens.signIn.title")}</Heading>
      <p className={styles.signinText}>{t("screens.signIn.text")}</p>
      <div className={styles.signinLanguage}>
        <LanguageControl size="sm" />
      </div>
    </main>
  );
}

/**
 * On every route change: the document title follows the page heading and keyboard focus moves to it,
 * so screen reader and keyboard users learn that the screen changed. Not on the first load.
 */
function RouteChange() {
  const { t } = useTranslation();
  const { pathname } = useLocation();
  const shown = useRef<string | null>(null);
  useEffect(() => {
    const heading = document.querySelector<HTMLElement>("main h1, h1");
    document.title = heading?.textContent ? t("app.titleWithPage", { page: heading.textContent }) : t("app.title");
    const changed = shown.current !== null && shown.current !== pathname;
    shown.current = pathname;
    if (!changed) return; // the first load (and React's development re-run of this effect) keeps focus where it is
    if (heading) {
      heading.tabIndex = -1;
      heading.focus({ preventScroll: false });
    }
    // `t` changes with the language, so the title is rewritten when the language changes
  }, [pathname, t]);
  return null;
}

export function App() {
  const { t } = useTranslation();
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
        <Route path="/now" element={<Placeholder title={t("screens.now.title")} sub={t("screens.now.sub")} />} />
        <Route path="/upcoming" element={<Placeholder title={t("screens.upcoming.title")} sub={t("screens.upcoming.sub")} />} />
        <Route path="/tasks" element={<Placeholder title={t("screens.tasks.title")} sub={t("screens.tasks.sub")} />} />
        <Route path="/tasks/new" element={<Editor />} />
        <Route path="/tasks/:taskId" element={<Editor />} />
        <Route path="/house" element={<HouseScreen />} />
        <Route path="*" element={<Navigate to="/now" replace />} />
      </Route>
      </Routes>
    </>
  );
}
