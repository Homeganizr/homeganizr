import { defineConfig, devices } from "@playwright/test";

// E2E_PORT is set per worktree (mise run worktree:env); 5199 in the main checkout.
const port = Number(process.env.E2E_PORT ?? 5199);

// Browsers live in node_modules (PLAYWRIGHT_BROWSERS_PATH=0, set by the npm scripts), never in a global location.
export default defineConfig({
  testDir: "./e2e",
  outputDir: "./test-results",
  fullyParallel: true,
  reporter: [["list"]],
  use: {
    baseURL: `http://localhost:${port}`,
    ...devices["Desktop Chrome"],
    // The browser language is pinned, so the specs read English whatever the machine is set to.
    locale: "en-US",
  },
  webServer: {
    command: `npm run dev -- --port ${port} --strictPort`,
    url: `http://localhost:${port}/components`,
    reuseExistingServer: !process.env.CI,
    timeout: 60_000,
  },
});
