// Runs the Playwright tests against the product as it is released: the Flutter app built in release mode, inside the Go
// binary that serves it. The database, the cache (scripts/scratch.mjs) and the folder of the pictures are scratch ones:
// created first, removed at the end, whatever the result. Arguments go on to `playwright test`.
//
// E2E_SKIP_APP_BUILD=1 keeps the app that the last run built (a build takes most of a minute). Use it when nothing changed
// in app/. It does nothing in CI, nor when the build in place is not one of these tests' own.
import { spawn, spawnSync } from "node:child_process";
import { existsSync, mkdtempSync, readFileSync, rmSync } from "node:fs";
import { createServer } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createScratch } from "./scratch.mjs";

const root = new URL("../../", import.meta.url).pathname;
// The app and the server must name the same release, or the app says that a new one is ready. No other text in the app is
// like it, so a test can put another one in its place.
const version = "v71.3.95";
const builtApp = `${root}backend/internal/webui/dist/main.dart.js`;

function build(what, command, args, options) {
  const result = spawnSync(command, args, { stdio: "inherit", ...options });
  if (result.status === 0) return;
  console.error(`e2e: building ${what} failed`);
  process.exit(result.status ?? 1);
}

const keepApp =
  process.env.E2E_SKIP_APP_BUILD === "1" &&
  !process.env.CI &&
  existsSync(builtApp) &&
  readFileSync(builtApp, "utf8").includes(version);
if (!keepApp)
  build("the app", "mise", ["run", "build:web"], { cwd: root, env: { ...process.env, HOMEGANIZR_VERSION: version } });
build(
  "the server",
  "go",
  ["build", "-ldflags", `-X main.version=${version}`, "-o", "../bin/homeganizr-e2e", "./cmd/homeganizr"],
  { cwd: `${root}backend/` },
);

/** A port that nobody listens on right now. */
const freePort = () =>
  new Promise((resolve, reject) => {
    const server = createServer();
    server.once("error", reject);
    server.listen(0, "127.0.0.1", () => {
      const { port } = server.address();
      server.close(() => resolve(port));
    });
  });

const port = await freePort();
const scratch = await createScratch("homeganizr_e2e");
const pictures = mkdtempSync(join(tmpdir(), "homeganizr-e2e-pictures-"));
let child;
// Playwright stops the server that it started on SIGINT only: a SIGTERM would leave it running.
const stop = () => child?.kill("SIGINT");
process.on("SIGINT", stop);
process.on("SIGTERM", stop);

const code = await new Promise((resolve) => {
  child = spawn("npx", ["playwright", "test", ...process.argv.slice(2)], {
    cwd: `${root}e2e/`,
    stdio: "inherit",
    env: {
      ...process.env,
      ...scratch.env,
      HOMEGANIZR_PICTURES_DIR: pictures,
      E2E_ORIGIN: `http://localhost:${port}`,
      E2E_VERSION: version,
      PLAYWRIGHT_BROWSERS_PATH: "0",
    },
  });
  child.once("error", () => resolve(1));
  child.once("exit", (status, signal) => resolve(status ?? (signal ? 1 : 0)));
});
scratch.drop();
rmSync(pictures, { recursive: true, force: true });
process.exit(code);
