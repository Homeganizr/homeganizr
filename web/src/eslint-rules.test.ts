import { ESLint } from "eslint";

// The rule that keeps literal text out of the screens (eslint.config.js), tried on small pieces of code.
const eslint = new ESLint({ cwd: process.cwd() });
async function problems(code: string, filePath = "src/Probe.tsx") {
  const [result] = await eslint.lintText(code, { filePath });
  return result.messages.map((m) => m.message);
}

test("text in any attribute is flagged, including one nobody listed", async () => {
  for (const attribute of ["message", "caption", "tooltip", "description", "emptyText", "ariaLabel"]) {
    const found = await problems(`export const screen = () => <Banner ${attribute}="Saved!" />;`);
    expect(found.join(), attribute).toContain("disallow literal string");
  }
  expect(await problems(`export const screen = () => <p>Hello there</p>;`)).not.toEqual([]);
});

test("attributes that are not language are allowed", async () => {
  const code = `export const screen = () => <Button variant="quiet" size="sm" to="/now" id="x" data-test="y" name="n" aria-current="page" className="c" />;`;
  expect(await problems(code)).toEqual([]);
});

test("in a .ts file, text set on the page or shown in a dialog is flagged", async () => {
  expect(await problems(`document.title = "Hello";`, "src/probe.ts")).not.toEqual([]);
  expect(await problems(`alert("Hello");`, "src/probe.ts")).not.toEqual([]);
  expect(await problems(`document.title = t("app.title");`, "src/probe.ts")).toEqual([]);
});
