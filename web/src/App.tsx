import { Navigate, Route, Routes, useParams } from "react-router";
import { ButtonLink } from "./components/Button/Button";
import { Heading, Label, Logo } from "./components/Type/Type";
import { AppShell } from "./shell/AppShell";
import { Placeholder } from "./shell/Placeholder";
import { ComponentsPage } from "./screens/Components/ComponentsPage";
import styles from "./App.module.css";

function Editor() {
  const { taskId } = useParams();
  return (
    <>
      <div className={styles.back}>
        <ButtonLink to="/tasks" variant="quiet" size="sm">
          Back to all tasks
        </ButtonLink>
      </div>
      <Placeholder title={taskId ? "Task editor" : "New task"} showAdd={false} />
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

export function App() {
  return (
    <Routes>
      <Route path="/" element={<Navigate to="/now" replace />} />
      <Route path="/signin" element={<SignIn />} />
      <Route path="/components" element={<ComponentsPage />} />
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
  );
}
