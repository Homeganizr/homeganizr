import { spawn } from "node:child_process";
import { randomInt } from "node:crypto";
import { once } from "node:events";
import { mkdtempSync, rmSync } from "node:fs";
import { createServer } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { setTimeout as sleep } from "node:timers/promises";
import { copyDatabase } from "../scripts/scratch.mjs";

const binary = new URL("../../bin/homeganizr-e2e", import.meta.url).pathname;

/** The code of the first run of every server here. */
export const setupCode = "code-of-the-browser-tests";

export type Server = { origin: string; stop: () => Promise<void> };

/**
 * A port that nobody listens on right now. It is below the range that systems take the ports of outgoing connections from
 * (32768 on Linux, 49152 on macOS): one of those could take it before the server does.
 */
async function freePort(): Promise<number> {
  for (;;) {
    const port = randomInt(20_000, 32_000);
    const server = createServer().listen(port, "127.0.0.1");
    const free = await once(server, "listening").then(
      () => true,
      () => false,
    );
    if (!free) continue;
    server.close();
    await once(server, "close");
    return port;
  }
}

/**
 * Starts the released server on an empty database and picture folder of its own: it waits for its first run. It gives the
 * app, the API and the live connection from one address, as in production.
 */
export async function startServer(): Promise<Server> {
  const port = await freePort();
  const origin = `http://localhost:${port}`;
  const database = copyDatabase(process.env.E2E_DATABASE!);
  const pictures = mkdtempSync(join(tmpdir(), "homeganizr-e2e-pictures-"));
  const child = spawn(binary, ["serve"], {
    stdio: ["ignore", "inherit", "inherit"],
    env: {
      ...process.env,
      ...database.env,
      HOMEGANIZR_ADDR: `127.0.0.1:${port}`,
      HOMEGANIZR_METRICS_ADDR: "127.0.0.1:0",
      HOMEGANIZR_PUBLIC_WEB_ORIGIN: origin,
      HOMEGANIZR_PICTURES_DIR: pictures,
      HOMEGANIZR_SETUP_CODE: setupCode,
      // Plain HTTP, as in development.
      HOMEGANIZR_SESSION_COOKIE_SECURE: "false",
      HOMEGANIZR_LOG_LEVEL: "warn",
      HOMEGANIZR_SMTP_ADDR: `localhost:${process.env.MAILPIT_SMTP_PORT ?? 11025}`,
      HOMEGANIZR_SMTP_MODE: "mailpit",
      HOMEGANIZR_SMTP_FROM: "homeganizr@example.test",
      HOMEGANIZR_SMTP_USERNAME: "",
      HOMEGANIZR_SMTP_PASSWORD: "",
    },
  });
  const exited = new Promise<void>((resolve) => {
    child.once("exit", () => resolve());
    child.once("error", () => resolve());
  });
  let running = true;
  void exited.then(() => (running = false));
  const stop = async () => {
    child.kill();
    await exited;
    rmSync(pictures, { recursive: true, force: true });
    database.drop();
  };

  const deadline = Date.now() + 20_000;
  while (running && Date.now() < deadline) {
    const answer = await fetch(`${origin}/api/v1/health`).catch(() => null);
    if (answer?.ok) return { origin, stop };
    await sleep(50);
  }
  await stop();
  throw new Error("the server did not start: its reason is above");
}
