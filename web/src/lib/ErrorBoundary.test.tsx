import { render, screen } from "@testing-library/react";
import { expect, test, vi } from "vitest";
import { ErrorBoundary } from "./ErrorBoundary";
import { reportError } from "./report-error";

vi.mock("./report-error", () => ({ reportError: vi.fn() }));

test("reports a child render exception and focuses the recovery heading", () => {
  const error = new Error("Synthetic component render error");

  function CrashingChild(): never {
    throw error;
  }

  render(
    <ErrorBoundary>
      <CrashingChild />
    </ErrorBoundary>,
    { onCaughtError: () => undefined },
  );

  expect(reportError).toHaveBeenCalledWith(error, "render error");
  expect(screen.getByRole("heading", { level: 1, name: "Sorry, the app ran into a problem" })).toHaveFocus();
  expect(screen.getByRole("button", { name: "Reload" })).toBeEnabled();
  expect(screen.getByRole("link", { name: "Back to Now" })).toHaveAttribute("href", "/now");
});
