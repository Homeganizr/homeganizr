import { defineConfig, devices } from "@playwright/test";

// scripts/e2e.mjs builds the server and makes the database that support/server.ts copies; start the tests with it.
if (!process.env.E2E_DATABASE) throw new Error("run the browser tests with `mise run e2e`");

export default defineConfig({
  testDir: "./tests",
  outputDir: "./test-results",
  fullyParallel: true,
  forbidOnly: !!process.env.CI,
  // In CI one retry, so that a timing flake does not cost a whole run. A test that passed only on its retry stays visible:
  // the report names it and its trace is kept. Locally: no retries.
  retries: process.env.CI ? 1 : 0,
  workers: 4,
  timeout: 60_000,
  expect: { timeout: 10_000 },
  reporter: process.env.CI
    ? [["list"], ["html", { open: "never" }], ["json", { outputFile: "test-results/results.json" }]]
    : [["list"]],
  use: {
    ...devices["Desktop Chrome"],
    trace: process.env.CI ? "on-first-retry" : "off",
    // The browser's language is pinned, so the tests read English whatever the machine is set to.
    locale: "en-US",
    screenshot: "only-on-failure",
    // Without WebGL, Flutter paints on the processor. In a browser without a graphics card (CI) that is several times faster
    // than WebGL, which would be emulated, and it is the same on every machine.
    launchOptions: { args: ["--disable-3d-apis"] },
    actionTimeout: 15_000,
  },
});
