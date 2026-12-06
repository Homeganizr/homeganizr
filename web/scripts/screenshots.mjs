// Captures /components and each shell route at 375px and 1280px into web/screenshots/ (git-ignored),
// for the design reviewer to compare with design/mockups/arcade/screenshots/.
// Usage: npm run screenshots   (starts the dev server itself unless SCREENSHOT_URL points at a running one)
import { chromium } from "@playwright/test";
import { spawn } from "node:child_process";
import { mkdirSync } from "node:fs";
import { setTimeout as sleep } from "node:timers/promises";

const port = process.env.SCREENSHOT_PORT ?? "5198";
const base = process.env.SCREENSHOT_URL ?? `http://localhost:${port}`;
const widths = [375, 1280];
const routes = {
  components: "/components",
  now: "/now",
  upcoming: "/upcoming",
  tasks: "/tasks",
  house: "/house",
  editor: "/tasks/new",
  signin: "/signin",
};
const out = new URL("../screenshots/", import.meta.url).pathname;
mkdirSync(out, { recursive: true });

let server;
if (!process.env.SCREENSHOT_URL) {
  server = spawn("npx", ["vite", "--port", port, "--strictPort"], { stdio: "ignore", detached: false });
  for (let i = 0; i < 60; i++) {
    try {
      await fetch(base);
      break;
    } catch {
      await sleep(500);
    }
  }
}

const browser = await chromium.launch();
try {
  for (const width of widths) {
    const page = await browser.newPage({ locale: "en-US", viewport: { width, height: width === 375 ? 812 : 800 } });
    for (const [name, path] of Object.entries(routes)) {
      await page.goto(base + path);
      await page.evaluate(() => document.fonts.ready);
      await sleep(300);
      await page.screenshot({ path: `${out}${name}-${width}.png`, fullPage: true });
      await page.screenshot({ path: `${out}${name}-${width}-viewport.png` });
      console.log(`${name}-${width}`);
    }
    await page.close();
  }
} finally {
  await browser.close();
  server?.kill();
}
