import { useSyncExternalStore } from "react";

/**
 * The version this build was made from, or "dev" for a development build and for a build whose version could not be
 * found (vite.config.ts gives it the way the backend's `version` is given: `git describe`).
 */
export const appVersion = (): string => __APP_VERSION__;

/** A release is a tag `vX.Y.Z` (or `X.Y.Z`). Anything else, like "dev", "v0.1.0-3-gabc123" or "abc123-dirty", is not. */
const release = /^v?(\d+\.\d+\.\d+)$/;

/** The number of a release version, or null when `version` is not a release. */
export function releaseOf(version: string): string | null {
  return release.exec(version)?.[1] ?? null;
}

/** Whether the server runs a different release than this build. False unless both are releases. */
export function isNewVersion(server: string | null, own: string = appVersion()): boolean {
  if (server === null) return false;
  const a = releaseOf(own);
  const b = releaseOf(server);
  return a !== null && b !== null && a !== b;
}

let newVersion = false;
const listeners = new Set<() => void>();

/**
 * What the server said its version is (its `hello`). Once it differs from this build's, the note is wanted until the
 * page is reloaded: a later `hello` (a rollback, a reconnect to another instance), a closed connection and a sign-out
 * do not take it back.
 */
export function setServerVersion(version: string) {
  if (newVersion || !isNewVersion(version)) return;
  newVersion = true;
  listeners.forEach((listener) => listener());
}

/** For tests: what a reload does. */
export function resetNewVersion() {
  newVersion = false;
  listeners.forEach((listener) => listener());
}

function subscribe(listener: () => void) {
  listeners.add(listener);
  return () => listeners.delete(listener);
}

/** Whether the shell should offer the refresh. */
export function useNewVersion(): boolean {
  return useSyncExternalStore(subscribe, () => newVersion);
}
