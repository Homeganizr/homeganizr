import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative } from "node:path";

const src = join(__dirname, "..");
const skip = new Set(["api/gen", "styles/tokens.css", "styles/tokens.test.ts"]);

function files(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const full = join(dir, name);
    const rel = relative(src, full);
    if (skip.has(rel)) return [];
    if (statSync(full).isDirectory()) return files(full);
    return /\.(css|tsx?)$/.test(name) ? [full] : [];
  });
}

const RAW_COLOUR = /#[0-9a-fA-F]{3,8}\b|\b(?:rgb|rgba|hsl|hsla|oklch|oklab|lab|lch|color)\(/;

function offenders(test: (line: string) => boolean) {
  return files(src).flatMap((file) =>
    readFileSync(file, "utf8")
      .split("\n")
      .flatMap((line, i) => (test(line) ? [`${relative(src, file)}:${i + 1}: ${line.trim()}`] : [])),
  );
}

test("raw colour values live only in styles/tokens.css", () => {
  expect(offenders((line) => RAW_COLOUR.test(line))).toEqual([]);
});

test("components use semantic variables, never the palette level", () => {
  expect(offenders((line) => line.includes("--palette-"))).toEqual([]);
});

test("the check itself catches a raw colour", () => {
  expect(RAW_COLOUR.test("color: #ff2e9a;")).toBe(true);
  expect(RAW_COLOUR.test("background: rgba(0, 0, 0, 0.5);")).toBe(true);
  expect(RAW_COLOUR.test("color: var(--text-strong);")).toBe(false);
  expect(RAW_COLOUR.test('<a href="#nav">')).toBe(false);
});
