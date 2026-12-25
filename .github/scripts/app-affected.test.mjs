// Tests of app-affected.sh, which selects the `app` job of the ci workflow, and of the gate that accepts a skipped `app` job.
// Run: mise run test:scripts
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const HERE = path.dirname(fileURLToPath(import.meta.url));
const SCRIPT = path.join(HERE, "app-affected.sh");
const decide = (paths) => spawnSync("sh", [SCRIPT], { input: paths.join("\n") + "\n", encoding: "utf8" }).stdout.trim();

test("the app, its sources, its tools and its job affect the app", () => {
  for (const p of ["app/lib/main.dart", "app/pubspec.lock", "app/README.md", "app/l10n/fr.json", "api/openapi.yaml", "backend/internal/toolcatalog/catalog_gen.go", "assets/icon.svg", "mise.toml", "mise.lock", ".github/workflows/ci.yml", ".github/scripts/app-affected.sh", ".github/actions/setup-tools/action.yml"]) {
    assert.equal(decide([p]), "app", p);
    assert.equal(decide(["backend/go.mod", "docs/index.md", p]), "app", `last: ${p}`);
  }
});

test("the rest of the repository does not", () => {
  for (const p of ["e2e/support/app.ts", "e2e/package-lock.json", "backend/cmd/homeganizr/main.go", "backend/internal/toolcatalogue/x.go", "docs/index.md", "api/oapi-codegen.yaml", "application/x", "e2e/app/x", "backend/mise.toml"]) {
    assert.equal(decide([p]), "not-app", p);
  }
});

test("odd input fails towards running the job", () => {
  assert.equal(decide([]), "app");
  assert.equal(decide(["docs/../app/lib/main.dart"]), "app");
  assert.equal(decide(['"docs/\\303\\251.md"']), "app");
});

// The gate's shell code is inside the workflow. It runs here as it is written there.
const workflow = readFileSync(path.join(HERE, "../workflows/ci.yml"), "utf8");
const gate = workflow
  .slice(workflow.lastIndexOf("        run: |\n") + "        run: |\n".length)
  .split("\n")
  .map((line) => line.slice(10))
  .join("\n");

const green = { CHANGES: "success", DOCS_ONLY: "false", APP_AFFECTED: "true", SECRETS: "success", CHECKS: "success", GO_LINT: "success", GO_TEST: "success", SCRIPTS: "success", APP: "success", APP_ANDROID: "success" };

function passes(results) {
  const dir = mkdtempSync(path.join(tmpdir(), "gate-"));
  try {
    const env = { PATH: process.env.PATH, GITHUB_STEP_SUMMARY: path.join(dir, "summary"), ...green, ...results };
    return spawnSync("bash", ["-e", "-c", gate], { env, encoding: "utf8" }).status === 0;
  } finally {
    rmSync(dir, { recursive: true });
  }
}

for (const job of ["APP", "APP_ANDROID"]) {
  test(`the gate accepts a skipped ${job} only when changes said that the app is not affected`, () => {
    assert.equal(passes({}), true);
    assert.equal(passes({ [job]: "skipped", APP_AFFECTED: "false" }), true);
    assert.equal(passes({ [job]: "skipped" }), false);
    assert.equal(passes({ [job]: "skipped", APP_AFFECTED: "" }), false);
    assert.equal(passes({ [job]: "skipped", APP_AFFECTED: "false", CHANGES: "failure" }), false);
    for (const result of ["failure", "cancelled", ""]) {
      assert.equal(passes({ [job]: result, APP_AFFECTED: "false" }), false, result);
    }
  });
}

test("a change that affects only the app does not excuse the other jobs", () => {
  assert.equal(passes({ SCRIPTS: "skipped" }), false);
  assert.equal(passes({ SCRIPTS: "skipped", APP: "skipped", APP_AFFECTED: "false" }), false);
  const skipped = { CHECKS: "skipped", GO_LINT: "skipped", GO_TEST: "skipped", SCRIPTS: "skipped" };
  assert.equal(passes({ ...skipped, APP: "skipped", APP_ANDROID: "skipped", DOCS_ONLY: "true", APP_AFFECTED: "false" }), true);
});
