import { Component, type ReactNode } from "react";
import { reportError } from "./report-error";

/**
 * Top-level error boundary. It reports the error and renders nothing: there is no fallback screen
 * yet (it needs translated text and a way to reload), so the app area goes blank as it did before.
 */
export class ErrorBoundary extends Component<{ children: ReactNode }, { failed: boolean }> {
  state = { failed: false };

  static getDerivedStateFromError() {
    return { failed: true };
  }

  componentDidCatch(error: unknown) {
    reportError(error, "render error");
  }

  render() {
    return this.state.failed ? null : this.props.children;
  }
}
