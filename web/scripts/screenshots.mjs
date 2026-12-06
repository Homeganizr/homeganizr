// Captures /components and each shell route at 375px and 1280px into web/screenshots/ (git-ignored),
// for the design reviewer to compare with design/mockups/arcade/screenshots/.
// Usage: npm run screenshots   (starts the web server and a backend itself, with the database up -- the
// mise task brings Docker up; this script creates, migrates and drops a scratch database of its own, never the development one
// -- unless SCREENSHOT_URL points at a running app, which must then allow the screens' sign-up)
// The screens behind sign-in are shot as a member of a household made for the run, through the API.
import { chromium } from "@playwright/test";
import { spawn } from "node:child_process";
import { randomBytes, randomInt } from "node:crypto";
import { mkdirSync } from "node:fs";
import { createServer } from "node:net";
import { setTimeout as sleep } from "node:timers/promises";
import { createScratch } from "./scratch.mjs";

const freePort = () =>
  new Promise((resolve, reject) => {
    const server = createServer();
    server.once("error", reject);
    server.listen(0, "127.0.0.1", () => {
      const { port: found } = server.address();
      server.close(() => resolve(found));
    });
  });

const port = process.env.SCREENSHOT_PORT ?? "5198";
const base = process.env.SCREENSHOT_URL ?? `http://localhost:${port}`;
const widths = [375, 1280];
// Before anyone is signed in, and behind sign-in.
const publicRoutes = { signin: "/signin", create: "/create" };
const memberRoutes = {
  components: "/components",
  now: "/now",
  upcoming: "/upcoming",
  tasks: "/tasks",
  house: "/house",
  editor: "/tasks/new",
};
const out = new URL("../screenshots/", import.meta.url).pathname;
mkdirSync(out, { recursive: true });

const servers = [];
let scratch;
if (!process.env.SCREENSHOT_URL) {
  scratch = await createScratch("homeganizr_screenshots");
  const backendPort = await freePort();
  // The backend: plain-HTTP cookie, and the loopback Vite proxy trusted so that each page can come from its own network address.
  servers.push(
    spawn("go", ["run", "./cmd/homeganizr", "serve"], {
      cwd: new URL("../../backend/", import.meta.url).pathname,
      stdio: "ignore",
      detached: true,
      env: {
        ...process.env,
        ...scratch.env,
        HOMEGANIZR_ADDR: `127.0.0.1:${backendPort}`,
        HOMEGANIZR_METRICS_ADDR: "127.0.0.1:0",
        HOMEGANIZR_SESSION_COOKIE_SECURE: "false",
        HOMEGANIZR_HTTP_TRUSTED_PROXIES: "127.0.0.1/32,::1/128",
        HOMEGANIZR_LOG_LEVEL: "warn",
      },
    }),
  );
  servers.push(
    spawn("npx", ["vite", "--port", port, "--strictPort", "--bypass-lock"], {
      stdio: "ignore",
      detached: true,
      env: { ...process.env, HOMEGANIZR_BACKEND_URL: `http://127.0.0.1:${backendPort}` },
    }),
  );
  for (let i = 0; i < 240; i++) {
    try {
      await fetch(base);
      if ((await fetch(`http://127.0.0.1:${backendPort}/api/v1/health`)).ok) break;
    } catch {
      /* not up yet */
    }
    await sleep(500);
  }
}

const browser = await chromium.launch();
try {
  for (const width of widths) {
    const height = width === 375 ? 812 : 800;
    const address = `10.${randomInt(0, 256)}.${randomInt(0, 256)}.${randomInt(1, 255)}`;
    const context = await browser.newContext({ locale: "en-US", viewport: { width, height }, extraHTTPHeaders: { "X-Forwarded-For": address } });
    const page = await context.newPage();
    const shoot = async (name, path) => {
      await page.goto(base + path);
      await page.evaluate(() => document.fonts.ready);
      await sleep(300);
      await page.screenshot({ path: `${out}${name}-${width}.png`, fullPage: true });
      await page.screenshot({ path: `${out}${name}-${width}-viewport.png` });
      console.log(`${name}-${width}`);
    };
    for (const [name, path] of Object.entries(publicRoutes)) await shoot(name, path);

    const created = await context.request.post(base + "/api/v1/households", {
      data: { name: "Sam", email: `screenshots-${randomBytes(6).toString("hex")}@example.com`, password: "correct horse battery", time_zone: "Europe/Paris" },
    });
    if (!created.ok()) throw new Error(`could not create the screenshots household: ${created.status()} ${await created.text()}`);
    for (const [name, path] of Object.entries(memberRoutes)) await shoot(name, path);
    await context.close();
  }
} finally {
  await browser.close();
  // each server leads its own process group, so that the program `go run` and `npx` started goes down with it
  for (const server of servers) {
    try {
      process.kill(-server.pid);
    } catch {
      /* already gone */
    }
  }
  // the backend may take a moment to let go of its connections; the drop forces them closed
  scratch?.drop();
}
