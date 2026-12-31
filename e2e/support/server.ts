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

export type Server = {
  origin: string;
  /** Stops the server and starts it again on the same address, database and pictures. */
  restart: () => Promise<void>;
  stop: () => Promise<void>;
};

/** The settings of a demo server, and how its visitors sign in. */
export const demo = {
  owner: { email: "owner@example.test", password: "a password for the demo" },
  env: (mode: "store" | "public") => ({
    HOMEGANIZR_DEMO_MODE: mode,
    HOMEGANIZR_DEMO_OWNER_EMAIL: demo.owner.email,
    HOMEGANIZR_DEMO_MEMBER_EMAIL: "member@example.test",
    HOMEGANIZR_DEMO_PASSWORD: demo.owner.password,
  }),
};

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
 * app, the API and the live connection from one address, as in production. extra are settings that this server alone has.
 */
export async function startServer(extra: Record<string, string> = {}): Promise<Server> {
  const port = await freePort();
  const origin = `http://localhost:${port}`;
  const database = copyDatabase(process.env.E2E_DATABASE!);
  const pictures = mkdtempSync(join(tmpdir(), "homeganizr-e2e-pictures-"));
  const env = {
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
    ...extra,
  };
  let kill = async () => {};
  const stop = async () => {
    await kill();
    rmSync(pictures, { recursive: true, force: true });
    database.drop();
  };
  const start = async () => {
    const child = spawn(binary, ["serve"], { stdio: ["ignore", "inherit", "inherit"], env });
    const exited = new Promise<void>((resolve) => {
      child.once("exit", () => resolve());
      child.once("error", () => resolve());
    });
    kill = async () => {
      child.kill();
      await exited;
    };
    let running = true;
    void exited.then(() => (running = false));
    const deadline = Date.now() + 20_000;
    while (running && Date.now() < deadline) {
      const answer = await fetch(`${origin}/api/v1/health`).catch(() => null);
      if (answer?.ok) return;
      await sleep(50);
    }
    await stop();
    throw new Error("the server did not start: its reason is above");
  };
  const restart = async () => {
    await kill();
    await start();
  };

  await start();
  return { origin, restart, stop };
}
