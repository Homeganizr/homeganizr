import { Component, type ReactNode } from "react";
import { CrashFallback } from "../screens/CrashFallback/CrashFallback";
import { reportError } from "./report-error";

/** Reports a render failure and offers recovery outside the app's providers. */
export class ErrorBoundary extends Component<{ children: ReactNode }, { failed: boolean }> {
  state = { failed: false };

  static getDerivedStateFromError() {
    return { failed: true };
  }

  componentDidCatch(error: unknown) {
    reportError(error, "render error");
  }

  render() {
    return this.state.failed ? <CrashFallback /> : this.props.children;
  }
}
