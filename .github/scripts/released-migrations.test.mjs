// Tests of released-migrations.sh, which keeps the migrations of a release as they were released.
// Run: mise run test:scripts
import assert from "node:assert/strict";
import { execFileSync, spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const HERE = path.dirname(fileURLToPath(import.meta.url));
const SCRIPT = path.join(HERE, "released-migrations.sh");
const FIRST = "backend/db/migrations/00001_schema.sql";
const SECOND = "backend/db/migrations/00002_more.sql";

// No GIT_* variable of a hook that runs these tests, and none of the machine's git configuration.
const env = {
  PATH: process.env.PATH,
  HOME: tmpdir(),
  GIT_CONFIG_NOSYSTEM: "1",
  GIT_CONFIG_GLOBAL: "/dev/null",
  GIT_AUTHOR_NAME: "t",
  GIT_AUTHOR_EMAIL: "t@example.test",
  GIT_COMMITTER_NAME: "t",
  GIT_COMMITTER_EMAIL: "t@example.test",
};

function repository(t) {
  const dir = mkdtempSync(path.join(tmpdir(), "released-"));
  t.after(() => rmSync(dir, { recursive: true }));
  const git = (...args) => execFileSync("git", args, { cwd: dir, env, encoding: "utf8", stdio: "pipe" });
  git("init", "-q", "-b", "main");
  mkdirSync(path.join(dir, path.dirname(FIRST)), { recursive: true });
  const repo = {
    dir,
    git,
    write: (file, text) => writeFileSync(path.join(dir, file), text),
    commit: (tag) => {
      git("add", "-A");
      git("commit", "-q", "--allow-empty", "-m", "c");
      if (tag) git("tag", tag);
    },
    check: (cwd = dir) => spawnSync("sh", [SCRIPT], { cwd, env, encoding: "utf8" }),
  };
  repo.write(FIRST, "one\n");
  return repo;
}

function refuses(result, ...words) {
  assert.equal(result.status, 1, result.stdout + result.stderr);
  for (const word of words) assert.ok(result.stderr.includes(word), `${word} in: ${result.stderr}`);
}

test("without a release it passes and says why", (t) => {
  const repo = repository(t);
  repo.commit("wip-something");
  repo.write(FIRST, "changed\n");
  const result = repo.check();
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.stdout, /no release tag/);
});

test("a new migration beside the released ones passes", (t) => {
  const repo = repository(t);
  repo.commit("v0.0.1");
  repo.write(SECOND, "two\n");
  assert.equal(repo.check().status, 0);
  repo.commit();
  assert.equal(repo.check().status, 0);
});

test("a changed migration is refused, committed or not", (t) => {
  const repo = repository(t);
  repo.commit("v0.0.1");
  repo.write(FIRST, "changed\n");
  refuses(repo.check(), FIRST, "v0.0.1", "new migration");
  repo.commit();
  refuses(repo.check(), FIRST, "v0.0.1");
  refuses(repo.check(path.join(repo.dir, "backend")), FIRST);
});

test("a renamed or removed migration is refused", (t) => {
  const repo = repository(t);
  repo.commit("v0.0.1");
  renameSync(path.join(repo.dir, FIRST), path.join(repo.dir, "backend/db/migrations/00001_first.sql"));
  refuses(repo.check(), FIRST, "gone");
  rmSync(path.join(repo.dir, "backend/db/migrations/00001_first.sql"));
  repo.commit();
  refuses(repo.check(), FIRST, "gone");
});

test("a migration is held to the first release that has it, by version and not by name order", (t) => {
  const repo = repository(t);
  repo.commit("v0.0.9");
  repo.write(FIRST, "changed\n");
  repo.write(SECOND, "two\n");
  repo.commit("v0.0.10");
  refuses(repo.check(), FIRST, "v0.0.9");
  repo.write(FIRST, "one\n");
  assert.equal(repo.check().status, 0, "put back, although the latest release has it changed");
  repo.write(SECOND, "changed\n");
  refuses(repo.check(), SECOND, "v0.0.10");
});

test("a release candidate counts, and comes before its release", (t) => {
  const repo = repository(t);
  repo.commit("v1.0.0-rc.1");
  repo.write(FIRST, "changed\n");
  repo.commit("v1.0.0");
  refuses(repo.check(), FIRST, "v1.0.0-rc.1");
});

test("a release that HEAD does not descend from does not count", (t) => {
  const repo = repository(t);
  repo.commit();
  repo.git("checkout", "-q", "-b", "other");
  repo.write(FIRST, "other\n");
  repo.commit("v0.0.1");
  repo.git("checkout", "-q", "main");
  assert.match(repo.check().stdout, /no release tag/);
});

test("a shallow clone is refused: it hides the releases", (t) => {
  const repo = repository(t);
  repo.commit("v0.0.1");
  repo.commit();
  const clone = path.join(repo.dir, "clone");
  repo.git("clone", "-q", "--depth", "1", `file://${repo.dir}`, clone);
  refuses(repo.check(clone), "shallow");
});

test("the ci workflow runs the check on a whole clone", () => {
  const workflow = readFileSync(path.join(HERE, "../workflows/ci.yml"), "utf8");
  const job = workflow.split(/^ {2}(?=[\w-]+:$)/m).find((part) => part.includes("mise run lint:migrations"));
  assert.match(job ?? "", /fetch-depth: 0/);
});
