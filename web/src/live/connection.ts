import type { QueryClient } from "@tanstack/react-query";
import { zWsMessage } from "../api/gen/zod.gen";
import { reportError } from "../lib/report-error";
import { sessionKeys } from "../session/queries";
import { applyMessage } from "./applyMessage";

/** The wait before the next try starts at `baseDelay` and doubles, up to `maxDelay`; each wait is drawn between half and all of it. */
export const baseDelay = 1_000;
export const maxDelay = 30_000;

/** A connection has proved itself once it has received `hello` and stayed open this long; only then do the waits start over. */
export const stableAfter = 5_000;

export function retryDelay(failures: number, random: () => number = Math.random): number {
  const full = Math.min(maxDelay, baseDelay * 2 ** failures);
  return Math.round(full / 2 + (random() * full) / 2);
}

/** The live endpoint on this origin: the page's own host and port, with ws or wss to match http or https. */
export function liveUrl(location: Pick<Location, "protocol" | "host"> = window.location): string {
  return `${location.protocol === "https:" ? "wss:" : "ws:"}//${location.host}/api/v1/live`;
}

/**
 * Sockets that were stopped while still connecting, until they have closed. A browser complains when a connecting
 * socket is closed, so such a socket is left to open and closed the instant it does (it delivers nothing and starts
 * nothing). Meanwhile no new connection is made, by any caller: the old attempt and its replacement are never both
 * alive.
 */
const settling = new Set<Promise<void>>();

/**
 * Opens the one live connection and keeps it open until `close()`. Messages are hints on top of the HTTP API:
 * - after a reconnect every query is refetched (what was missed while away);
 * - a try that did not even open refetches `me`: a browser cannot see why a handshake was refused, and an answer
 *   "not signed in" there ends the session, which closes this connection;
 * - a message that is not in the contract is reported and otherwise ignored.
 * Nothing here tells the person about the connection.
 */
export function openLiveConnection(queryClient: QueryClient, url: string = liveUrl()): { close: () => void } {
  let socket: WebSocket | null = null;
  let timer: ReturnType<typeof setTimeout> | undefined;
  let stopped = false;
  let failures = 0;
  let retrying = false; // an earlier socket of this connection ended, opened or not: the next open is a reconnect
  let stale = false; // a socket ended and every query has not been refetched since
  let lastRefresh = -Infinity; // when every query was last marked stale
  let proof: ReturnType<typeof setTimeout> | undefined; // runs when the open socket has proved itself

  /** Everything may have changed while away. Not more than once per `maxDelay` unless the connection has proved itself: a server that keeps closing us gets no refetch storm. */
  function refresh(force: boolean) {
    if (!stale) return;
    if (!force && Date.now() - lastRefresh < maxDelay) return; // done when this connection proves itself
    stale = false;
    lastRefresh = Date.now();
    void queryClient.invalidateQueries();
  }

  function stop() {
    stopped = true;
    clearTimeout(timer);
    clearTimeout(proof);
    const s = socket;
    socket = null;
    if (!s) return;
    s.onmessage = s.onerror = null;
    if (s.readyState === WebSocket.CONNECTING) {
      // Closing a socket that is still connecting makes the browser complain: let it open, then close it.
      const done = new Promise<void>((resolve) => {
        s.onopen = () => s.close();
        s.onclose = () => resolve();
      });
      settling.add(done);
      void done.then(() => settling.delete(done));
    } else {
      s.onopen = s.onclose = null;
      s.close();
    }
  }

  function handle(data: unknown) {
    let value: unknown;
    try {
      value = typeof data === "string" ? JSON.parse(data) : undefined;
    } catch {
      value = undefined;
    }
    // Only the check's verdict is reported, never the message itself (it may carry what a member wrote).
    const parsed = zWsMessage.safeParse(value);
    if (!parsed.success) return reportError(parsed.error, "live message");
    applyMessage(queryClient, parsed.data, { stop });
    if (parsed.data.type === "hello" && !stopped && proof === undefined) {
      proof = setTimeout(() => {
        failures = 0;
        refresh(true);
      }, stableAfter);
    }
  }

  function connect() {
    if (stopped) return;
    if (settling.size > 0) return void Promise.all([...settling]).then(connect); // a stopped attempt is still ending
    const ws = new WebSocket(url);
    socket = ws;
    let opened = false;
    ws.onopen = () => {
      opened = true;
      if (retrying) refresh(false); // even if no try ever opened in between
    };
    ws.onmessage = (event: MessageEvent) => handle(event.data);
    ws.onclose = () => {
      if (stopped) return;
      socket = null;
      retrying = stale = true;
      clearTimeout(proof);
      proof = undefined;
      if (!opened) void queryClient.refetchQueries({ queryKey: sessionKeys.me });
      timer = setTimeout(connect, retryDelay(failures));
      failures += 1; // each wait in a row is longer; a proven connection starts over
    };
  }

  connect();
  return { close: stop };
}
