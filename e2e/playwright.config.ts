import { defineConfig, devices } from "@playwright/test";

// scripts/e2e.mjs builds the server, finds the port and makes the scratch database; start the tests with it.
const origin = process.env.E2E_ORIGIN;
if (!origin) throw new Error("run the browser tests with `mise run e2e`");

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
    baseURL: origin,
    trace: process.env.CI ? "on-first-retry" : "off",
    // The browser's language is pinned, so the tests read English whatever the machine is set to.
    locale: "en-US",
    screenshot: "only-on-failure",
    // Without WebGL, Flutter paints on the processor. In a browser without a graphics card (CI) that is several times faster
    // than WebGL, which would be emulated, and it is the same on every machine.
    launchOptions: { args: ["--disable-3d-apis"] },
    actionTimeout: 15_000,
  },
  webServer: {
    // The server gives the app, the API and the live connection from one address, as in production.
    command: "exec ../bin/homeganizr-e2e serve",
    url: `${origin}/api/v1/health`,
    env: {
      HOMEGANIZR_ADDR: `127.0.0.1:${new URL(origin).port}`,
      HOMEGANIZR_METRICS_ADDR: "127.0.0.1:0",
      HOMEGANIZR_PUBLIC_WEB_ORIGIN: origin,
      // Plain HTTP, as in development.
      HOMEGANIZR_SESSION_COOKIE_SECURE: "false",
      HOMEGANIZR_HOUSEHOLDS_CREATION_OPEN: "true",
      // The browser is on the loopback address, which counts as a trusted proxy here: a test says with X-Forwarded-For which
      // network address it comes from. Each test has its own, so the limits kept per address never couple two tests.
      HOMEGANIZR_HTTP_TRUSTED_PROXIES: "127.0.0.1/32,::1/128",
      HOMEGANIZR_LOG_LEVEL: "warn",
      HOMEGANIZR_SMTP_ADDR: `localhost:${process.env.MAILPIT_SMTP_PORT ?? 1025}`,
      HOMEGANIZR_SMTP_MODE: "mailpit",
      HOMEGANIZR_SMTP_FROM: "homeganizr@example.test",
      HOMEGANIZR_SMTP_USERNAME: "",
      HOMEGANIZR_SMTP_PASSWORD: "",
      // All tests share one server: its limit on invite mails as a whole must not make an unrelated test fail.
      HOMEGANIZR_INVITES_DEPLOYMENT_MAIL_LIMIT: "100000",
    },
    reuseExistingServer: false,
    timeout: 60_000,
  },
});
