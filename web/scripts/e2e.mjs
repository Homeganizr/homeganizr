// Runs the Playwright specs against a scratch database and cache (scripts/scratch.mjs): created and migrated first,
// dropped at the end, whatever the result. Arguments go on to `playwright test`.
import { spawn } from "node:child_process";
import { createScratch } from "./scratch.mjs";

const scratch = await createScratch("homeganizr_e2e");
let child;
const stop = (signal) => () => child?.kill(signal);
process.on("SIGINT", stop("SIGINT"));
process.on("SIGTERM", stop("SIGTERM"));

const code = await new Promise((resolve) => {
  child = spawn("npx", ["playwright", "test", ...process.argv.slice(2)], {
    cwd: new URL("../", import.meta.url).pathname,
    stdio: "inherit",
    env: { ...process.env, ...scratch.env, PLAYWRIGHT_BROWSERS_PATH: "0" },
  });
  child.once("error", () => resolve(1));
  child.once("exit", (status, signal) => resolve(status ?? (signal ? 1 : 0)));
});
scratch.drop();
process.exit(code);
