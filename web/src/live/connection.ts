import type { QueryClient } from "@tanstack/react-query";
import { zWsMessage } from "../api/gen/zod.gen";
import { reportError } from "../lib/report-error";
import { applyMeUpdated, endSession, meKey } from "../session/session";
import { setServerVersion } from "./version";

/** The wait before the next try starts at `baseDelay` and doubles, up to `maxDelay`; each wait is drawn between half and all of it. */
export const baseDelay = 1_000;
export const maxDelay = 30_000;

export function retryDelay(failures: number, random: () => number = Math.random): number {
  const full = Math.min(maxDelay, baseDelay * 2 ** failures);
  return Math.round(full / 2 + (random() * full) / 2);
}

/** The live endpoint on this origin: the page's own host and port, with ws or wss to match http or https. */
export function liveUrl(location: Pick<Location, "protocol" | "host"> = window.location): string {
  return `${location.protocol === "https:" ? "wss:" : "ws:"}//${location.host}/api/v1/live`;
}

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
  let wasOpen = false; // an earlier socket of this connection opened: the next open is a reconnect

  function stop() {
    stopped = true;
    clearTimeout(timer);
    setServerVersion(null);
    const s = socket;
    socket = null;
    if (!s) return;
    s.onmessage = s.onclose = s.onerror = null;
    // Closing a socket that is still connecting makes the browser complain: let it open, then close it.
    if (s.readyState === WebSocket.CONNECTING) {
      s.onopen = () => s.close();
    } else {
      s.onopen = null;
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
    const message = parsed.data;
    switch (message.type) {
      case "hello":
        return setServerVersion(message.version);
      case "me.updated":
        return applyMeUpdated(queryClient, message.me);
      case "session.ended":
        stop();
        return endSession(queryClient);
    }
  }

  function connect() {
    if (stopped) return;
    const ws = new WebSocket(url);
    socket = ws;
    let opened = false;
    ws.onopen = () => {
      opened = true;
      failures = 0;
      if (wasOpen) void queryClient.invalidateQueries(); // everything may have changed while away
      wasOpen = true;
    };
    ws.onmessage = (event: MessageEvent) => handle(event.data);
    ws.onclose = () => {
      if (stopped) return;
      socket = null;
      if (!opened) void queryClient.refetchQueries({ queryKey: meKey });
      timer = setTimeout(connect, retryDelay(failures));
      failures += 1; // each wait in a row is longer; an open connection starts over
    };
  }

  connect();
  return { close: stop };
}
