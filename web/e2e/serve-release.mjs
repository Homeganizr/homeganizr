import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import process from "node:process";
import { build, preview } from "vite";

// Keep the release build used by the browser tests separate from the working tree's own build.
const outDir = mkdtempSync(join(tmpdir(), "homeganizr-e2e-release-"));
process.once("exit", () => rmSync(outDir, { recursive: true, force: true }));
const shutdown = new Promise((resolve) => {
  process.once("SIGTERM", resolve);
  process.once("SIGINT", resolve);
});

await build({ build: { outDir, emptyOutDir: true } });
const server = await preview({
  build: { outDir },
  preview: { port: Number(process.env.E2E_RELEASE_WEB_PORT), strictPort: true },
});
await shutdown;
await server.close();
