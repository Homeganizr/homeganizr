import { join } from "node:path";
import { build, type Rollup } from "vite";
import viteConfig from "../../vite.config";
import { cssTimeMs } from "../lib/cssTime";

/**
 * The production build minifies the stylesheet (`6000ms` becomes `6s`), and JavaScript reads some tokens back from it:
 * the Undo window. This builds the token file the way `vite build` does and reads the times the way the app does.
 *
 * It builds with `configFile: false` and Vite's own defaults for the CSS, which are what `web/vite.config.ts` gives the
 * real build while it has no `build` section. Keep the two in step: the test below fails if the config gets one.
 */
async function builtTokens(): Promise<string> {
  const result = await build({
    root: join(__dirname, "../.."),
    configFile: false,
    logLevel: "silent",
    build: { write: false, minify: true, cssMinify: true, rollupOptions: { input: join(__dirname, "tokens.css") } },
  });
  const outputs = (Array.isArray(result) ? result : [result]).flatMap((r) => ("output" in r ? r.output : []));
  const css = outputs.filter((o): o is Rollup.OutputAsset => o.type === "asset" && o.fileName.endsWith(".css"));
  return css.map((o) => String(o.source)).join("\n");
}

const tokenIn = (css: string, name: string) => new RegExp(`${name}\\s*:\\s*([^;}]*)`).exec(css)?.[1] ?? "";

test("the times JavaScript reads from the built stylesheet are 6000 and 260 milliseconds", async () => {
  const css = await builtTokens();
  expect(cssTimeMs(tokenIn(css, "--motion-undo"))).toBe(6000);
  expect(cssTimeMs(tokenIn(css, "--motion-leave"))).toBe(260);
}, 30_000);

test("vite.config.ts has no build options, so the build above is the real build", () => {
  const config = typeof viteConfig === "function" ? viteConfig({ command: "build", mode: "production" }) : viteConfig;
  expect((config as { build?: unknown }).build).toBeUndefined();
});
