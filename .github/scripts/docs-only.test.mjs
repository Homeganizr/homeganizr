// Tests of docs-only.sh, the gate that lets the ci workflow skip the heavy jobs for a change that touches only documents, the public guide and agent files.
// Run: mise run test:scripts
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import path from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const SCRIPT = path.join(path.dirname(fileURLToPath(import.meta.url)), "docs-only.sh");
const decide = (paths) => spawnSync("sh", [SCRIPT], { input: paths.join("\n") + "\n", encoding: "utf8" }).stdout.trim();

test("documents and agent files alone are docs-only", () => {
  for (const p of ["docs/workflow.md", "AGENTS.md", "README.md", "CLAUDE.md", ".claude/agents/qa.md", ".claude/skills/orchestrator", ".agents/skills/orchestrator/SKILL.md", ".agents/skills/simple-english.LICENSE"]) {
    assert.equal(decide([p]), "docs-only", p);
  }
  assert.equal(decide([".claude/skills/qa", ".agents/skills/qa/SKILL.md", "docs/index.md"]), "docs-only");
});

test("one path that is code makes the whole change code", () => {
  assert.equal(decide([".agents/skills/qa/SKILL.md", "app/lib/main.dart"]), "code");
  assert.equal(decide([".agents/skills/qa/SKILL.md", ".github/workflows/ci.yml"]), "code");
  assert.equal(decide([".agents/skills/qa/SKILL.md", "skills-lock.json"]), "code");
});

test("names that only look like the agent folders are code", () => {
  for (const p of [".agents", ".agentsx/a.md", "app/.agents/skills/a/SKILL.md", ".agents.md", "agents/a.md", "app/README.md"]) {
    assert.equal(decide([p]), "code", p);
  }
});

test("guide pages alone are docs-only", () => {
  assert.equal(decide(["guide/README.md", "guide/hosting/install.md", "guide/using/tasks.md"]), "docs-only");
});

test("guide pages with code are code", () => {
  assert.equal(decide(["guide/README.md", "app/lib/main.dart"]), "code");
  // A file moved from code into guide/: git lists the old path too (--no-renames).
  assert.equal(decide(["app/lib/main.dart", "guide/main.dart"]), "code");
});

test("names that only look like the guide folder are code", () => {
  for (const p of ["guide", "guidefoo/x.md", "app/guide/x.md"]) {
    assert.equal(decide([p]), "code", p);
  }
});

test("odd input fails towards code", () => {
  assert.equal(decide([]), "code");
  assert.equal(decide([".agents/../app/lib/main.dart"]), "code");
  assert.equal(decide(['".agents/skills/\\303\\251.md"']), "code");
});
