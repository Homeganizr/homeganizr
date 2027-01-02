// Tests of released-contract.sh, which refuses a contract change that breaks a released app or server.
// They run the real oasdiff, which mise brings. Run: mise run test:scripts
import assert from "node:assert/strict";
import { execFileSync, spawnSync } from "node:child_process";
import { copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const HERE = path.dirname(fileURLToPath(import.meta.url));
const SCRIPT = path.join(HERE, "released-contract.sh");
const LEVELS = path.join(HERE, "../../api/contract-levels.txt");
const ACCEPTED = path.join(HERE, "../../api/accepted-breaks.md");
const CONTRACT = "api/openapi.yaml";

// The released contract of every test. Each row below changes it in one way.
const RELEASED = `openapi: 3.0.3
info: {title: t, version: 0.1.0}
paths:
  /things:
    get:
      parameters:
        - {name: filter, in: query, required: false, schema: {type: string, maxLength: 50}}
      responses:
        "200":
          description: ok
          content: {application/json: {schema: {$ref: "#/components/schemas/Thing"}}}
    patch:
      responses:
        "200":
          description: ok
          headers: {Retry-After: {schema: {type: integer}}}
          content: {application/json: {schema: {$ref: "#/components/schemas/Detail"}}}
    post:
      requestBody:
        required: true
        content: {application/json: {schema: {$ref: "#/components/schemas/NewThing"}}}
      responses:
        "201": {description: made}
        "204": {description: nothing to do}
    delete:
      responses:
        "204": {description: gone}
components:
  schemas:
    Thing:
      type: object
      required: [id, size, colour, closed, kind]
      properties:
        id: {type: string}
        size: {type: integer}
        weight: {type: number}
        note: {type: string}
        empty: {type: string, nullable: true}
        colour: {type: string, enum: [red, blue]}
        closed: {$ref: "#/components/schemas/Closed"}
        kind: {$ref: "#/components/schemas/Kind"}
        one: {$ref: "#/components/schemas/Round"}
        list: {type: array, items: {$ref: "#/components/schemas/Round"}}
    Detail:
      allOf:
        - {$ref: "#/components/schemas/Thing"}
        - {type: object, properties: {more: {type: string}}}
    Closed:
      type: object
      additionalProperties: false
      required: [a]
      properties:
        a: {type: string}
    Kind:
      oneOf:
        - {$ref: "#/components/schemas/Round"}
        - {$ref: "#/components/schemas/Square"}
      discriminator:
        propertyName: kind
        mapping:
          round: "#/components/schemas/Round"
          square: "#/components/schemas/Square"
    Round: {type: object, required: [kind], properties: {kind: {type: string, enum: [round]}, r: {type: integer}}}
    Square: {type: object, required: [kind], properties: {kind: {type: string, enum: [square]}, side: {type: integer}}}
    Flat: {type: object, required: [kind], properties: {kind: {type: string, enum: [flat]}}}
    NewThing:
      type: object
      additionalProperties: false
      required: [name]
      properties:
        name: {type: string, maxLength: 100}
        count: {type: integer}
        shade: {type: string, enum: [light, dark]}
    WSMessage:
      oneOf:
        - {$ref: "#/components/schemas/WSHello"}
        - {$ref: "#/components/schemas/WSTasksChanged"}
      discriminator:
        propertyName: type
        mapping:
          hello: "#/components/schemas/WSHello"
          tasks.changed: "#/components/schemas/WSTasksChanged"
    WSHello:
      type: object
      additionalProperties: false
      required: [type, version]
      properties:
        type: {type: string, enum: [hello]}
        version: {type: string}
    WSTasksChanged:
      type: object
      additionalProperties: false
      required: [type]
      properties:
        type: {type: string, enum: [tasks.changed]}
    WSItemsChanged:
      type: object
      additionalProperties: false
      required: [type]
      properties:
        type: {type: string, enum: [items.changed]}
`;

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

// The contract with each text replaced. A text that is not there exactly once is a mistake in the test.
function changed(...replacements) {
  return replacements.reduce((text, [from, to]) => {
    assert.equal(text.split(from).length, 2, `not there once: ${from}`);
    return text.replace(from, () => to);
  }, RELEASED);
}

function repository(t, { tag = "v0.0.1" } = {}) {
  const dir = mkdtempSync(path.join(tmpdir(), "contract-"));
  t.after(() => rmSync(dir, { recursive: true }));
  const git = (...args) => execFileSync("git", args, { cwd: dir, env, encoding: "utf8", stdio: "pipe" });
  git("init", "-q", "-b", "main");
  mkdirSync(path.join(dir, "api"));
  copyFileSync(LEVELS, path.join(dir, "api/contract-levels.txt"));
  copyFileSync(ACCEPTED, path.join(dir, "api/accepted-breaks.md"));
  const repo = {
    dir,
    git,
    write: (text) => writeFileSync(path.join(dir, CONTRACT), text),
    accept: (text) => writeFileSync(path.join(dir, "api/accepted-breaks.md"), text),
    commit: (name) => {
      git("add", "-A");
      git("commit", "-q", "--allow-empty", "-m", "c");
      if (name) git("tag", name);
    },
    check: (cwd = dir) => spawnSync("sh", [SCRIPT], { cwd, env, encoding: "utf8" }),
  };
  repo.write(RELEASED);
  repo.commit(tag);
  return repo;
}

function passes(result, word = "breaks nothing") {
  assert.equal(result.status, 0, result.stdout + result.stderr);
  assert.ok(result.stdout.includes(word), result.stdout);
}

function refuses(result, ...words) {
  assert.equal(result.status, 1, result.stdout + result.stderr);
  for (const word of words) assert.ok(result.stderr.includes(word), `${word} in: ${result.stderr}`);
}

const ROUND = '{$ref: "#/components/schemas/Round"}';
const A_UNION = '{oneOf: [{$ref: "#/components/schemas/Round"}, {$ref: "#/components/schemas/Flat"}], discriminator: {propertyName: kind, mapping: {round: "#/components/schemas/Round", flat: "#/components/schemas/Flat"}}}';
const ITEMS_MESSAGE = [
  ['        - {$ref: "#/components/schemas/WSTasksChanged"}\n', '        - {$ref: "#/components/schemas/WSTasksChanged"}\n        - {$ref: "#/components/schemas/WSItemsChanged"}\n'],
  ['          tasks.changed: "#/components/schemas/WSTasksChanged"\n', '          tasks.changed: "#/components/schemas/WSTasksChanged"\n          items.changed: "#/components/schemas/WSItemsChanged"\n'],
];

// What changes, the rule of oasdiff that must report it, and the change.
const BREAKS = [
  ["an operation is removed", "api-removed-without-deprecation", ['    delete:\n      responses:\n        "204": {description: gone}\n', ""]],
  ["a success status is removed", "response-success-status-removed", ['        "204": {description: nothing to do}\n', ""]],
  ["a success status is added", "response-success-status-added", ['        "204": {description: nothing to do}\n', '        "204": {description: nothing to do}\n        "202": {description: later}\n']],
  ["a required field of an answer is removed", "response-required-property-removed", ["required: [id, size,", "required: [size,"], ["        id: {type: string}\n", ""]],
  ["an optional field of an answer is removed", "response-optional-property-removed", ["        note: {type: string}\n", ""]],
  ["a field of an answer becomes optional", "response-property-became-optional", ["required: [id, size,", "required: [id,"]],
  ["a field of an answer becomes nullable", "response-property-became-nullable", ["note: {type: string}", "note: {type: string, nullable: true}"]],
  ["a field of an answer is no longer null", "response-property-became-not-nullable", ["empty: {type: string, nullable: true}", "empty: {type: string}"]],
  ["a required field is added to an answer", "response-required-property-added", ["required: [id, size,", "required: [id, size, fresh,"], ["        note: {type: string}\n", "        note: {type: string}\n        fresh: {type: string}\n"]],
  ["an optional field of an answer becomes required", "response-property-became-required", ["required: [id, size,", "required: [id, size, note,"]],
  ["a field of an answer changes its type", "response-property-type-changed", ["size: {type: integer}", "size: {type: string}"]],
  ["a field of an answer gets a narrower type", "response-property-type-specialized", ["weight: {type: number}", "weight: {type: integer}"]],
  ["a field is added to a closed shape of an answer", "response-optional-property-added", ["        a: {type: string}\n", "        a: {type: string}\n        b: {type: string}\n"]],
  ["a field of an answer becomes one of several kinds", "response-property-one-of-added", [`one: ${ROUND}`, `one: ${A_UNION}`]],
  ["the entries of a list become one of several kinds", "response-property-one-of-added", [`items: ${ROUND}`, `items: ${A_UNION}`]],
  ["an answer becomes one of several kinds", "response-body-wrapped-in-one-of-original-preserved", ['schema: {$ref: "#/components/schemas/Detail"}', 'schema: {oneOf: [{$ref: "#/components/schemas/Detail"}, {$ref: "#/components/schemas/Flat"}]}']],
  ["a field of a part of an answer is removed", "response-optional-property-removed", ["properties: {more: {type: string}}", "properties: {}"]],
  ["a header of an answer is removed", "optional-response-header-removed", ["          headers: {Retry-After: {schema: {type: integer}}}\n", ""]],
  ["a kind of answer gets another name", "response-property-discriminator-mapping-deleted", ['          square: "#/', '          box: "#/'], ["enum: [square]", "enum: [box]"]],
  ["a required field is added to a request", "new-required-request-property", ["required: [name]", "required: [name, fresh]"], ["        count: {type: integer}\n", "        count: {type: integer}\n        fresh: {type: string}\n"]],
  ["an optional field of a request becomes required", "request-property-became-required", ["required: [name]", "required: [name, count]"]],
  ["a required parameter is added", "new-required-request-parameter", ["      parameters:\n", "      parameters:\n        - {name: fresh, in: query, required: true, schema: {type: string}}\n"]],
  ["a field of a request is removed", "request-property-removed", ["        count: {type: integer}\n", ""]],
  ["a field of a request changes its type", "request-property-type-changed", ["count: {type: integer}", "count: {type: string}"]],
  ["a field of a request gets a wider type", "request-property-type-generalized", ["count: {type: integer}", "count: {type: number}"]],
  ["an enum value of a request is removed", "request-property-enum-value-removed", ["enum: [light, dark]", "enum: [light]"]],
  ["a limit of a request field is tighter", "request-property-max-length-decreased", ["maxLength: 100", "maxLength: 50"]],
  ["a limit of a parameter is tighter", "request-parameter-max-length-decreased", ["maxLength: 50", "maxLength: 20"]],
  ["an optional field is added to a live message", "response-optional-property-added", ["        version: {type: string}\n", "        version: {type: string}\n        fresh: {type: string}\n"]],
  ["a field of a live message is removed", "response-required-property-removed", ["required: [type, version]", "required: [type]"], ["        version: {type: string}\n", ""]],
  ["a live message is removed", "response-body-discriminator-mapping-deleted", ['        - {$ref: "#/components/schemas/WSTasksChanged"}\n', ""], ['          tasks.changed: "#/components/schemas/WSTasksChanged"\n', ""]],
  ["a live message gets another name", "response-body-discriminator-mapping-deleted", ['          tasks.changed: "#/', '          tasks.updated: "#/'], ["enum: [tasks.changed]", "enum: [tasks.updated]"]],
];

for (const [name, rule, ...replacements] of BREAKS) {
  test(`refused: ${name}`, (t) => {
    const repo = repository(t);
    repo.write(changed(...replacements));
    refuses(repo.check(), `[${rule}]`, "release v0.0.1", "ask the owner");
  });
}

const HARMLESS = [
  ["nothing"],
  ["an operation is added", ["  /things:\n", '  /more:\n    get:\n      responses:\n        "200": {description: ok}\n  /things:\n']],
  ["an optional field is added to an open shape of an answer", ["        note: {type: string}\n", "        note: {type: string}\n        fresh: {type: string}\n"]],
  ["an enum value is added to an answer", ["enum: [red, blue]", "enum: [red, blue, green]"]],
  ["a kind is added to an answer", ['        - {$ref: "#/components/schemas/Square"}\n', '        - {$ref: "#/components/schemas/Square"}\n        - {$ref: "#/components/schemas/Flat"}\n'], ['          square: "#/components/schemas/Square"\n', '          square: "#/components/schemas/Square"\n          flat: "#/components/schemas/Flat"\n']],
  ["a field moves between the parts of an answer", ["properties: {more: {type: string}}", "properties: {}"], ["        note: {type: string}\n", "        note: {type: string}\n        more: {type: string}\n"]],
  ["a new error answer", ['        "201": {description: made}\n', '        "201": {description: made}\n        "409": {description: taken}\n']],
  ["an optional field is added to a request", ["        count: {type: integer}\n", "        count: {type: integer}\n        fresh: {type: string}\n"]],
  ["a live message is added", ...ITEMS_MESSAGE],
];

for (const [name, ...replacements] of HARMLESS) {
  test(`passes: ${name}`, (t) => {
    const repo = repository(t);
    repo.write(changed(...replacements));
    passes(repo.check());
  });
}

test("a new kind in one place does not hide a field that becomes one of several kinds", (t) => {
  const repo = repository(t);
  const kind = HARMLESS.find(([name]) => name === "a kind is added to an answer").slice(1);
  repo.write(changed(...kind, [`one: ${ROUND}`, `one: ${A_UNION}`]));
  const result = repo.check();
  refuses(result, "to the `one` response property");
  assert.ok(!result.stderr.includes("to the `kind` response property"), result.stderr);
});

const LATER = changed(['        "204": {description: nothing to do}\n', '        "204": {description: nothing to do}\n        "202": {description: later}\n']);
const ACCEPT_LATER = "- POST /things added the success response with the status `202`. Reason: no other way. Decided by: the owner, 2027-01-31.\n";

test("the change is found committed or not, and from any folder", (t) => {
  const repo = repository(t);
  repo.write(LATER);
  refuses(repo.check(path.join(repo.dir, "api")), "POST /things", "`202`");
  repo.commit();
  refuses(repo.check(), "POST /things", "`202`");
});

test("an accepted break passes, and hides no other", (t) => {
  const repo = repository(t);
  repo.accept(`# Accepted\n\n## Since v0.0.1\n\n${ACCEPT_LATER}`);
  repo.write(LATER);
  passes(repo.check(), "1 accepted");
  repo.write(LATER.replace("        note: {type: string}\n", ""));
  const result = repo.check();
  refuses(result, "`note`");
  assert.ok(!result.stderr.includes("`202`"), result.stderr);
});

test("an acceptance under another release, or under none, is ignored", (t) => {
  const repo = repository(t, { tag: "v0.0.10" });
  repo.write(LATER);
  for (const heading of ["## Since v0.0.9", "## Since v0.0.1", "## Since v0.0.100", "Since v0.0.10"]) {
    repo.accept(`${heading}\n\n${ACCEPT_LATER}`);
    refuses(repo.check(), "`202`");
  }
  repo.accept(`## Since v0.0.10\n\n## Since v0.0.9\n\n${ACCEPT_LATER}`);
  refuses(repo.check(), "`202`");
});

test("an acceptance says its reason and who decided", (t) => {
  const repo = repository(t);
  repo.write(LATER);
  repo.accept(`## Since v0.0.1\n\n${ACCEPT_LATER.replace(/ Decided by.*/, "")}`);
  refuses(repo.check(), "Decided by");
});

test("the example in the file of accepted breaks accepts nothing", () => {
  const text = readFileSync(ACCEPTED, "utf8");
  assert.match(text, /^# .*\n\nOnly the owner adds a line to this file\./);
  assert.ok(text.indexOf("- POST /api/v1/things") < (text.search(/^## /m) + 1 || Infinity));
});

test("the newest release is the base, by version and not by name order", (t) => {
  const repo = repository(t, { tag: "v0.0.9" });
  repo.write(LATER);
  repo.commit("v0.0.10");
  passes(repo.check(), "v0.0.10");
});

test("without a release it passes and says why", (t) => {
  const repo = repository(t, { tag: "wip-something" });
  repo.write(LATER);
  passes(repo.check(), "no release tag");
});

test("a release that HEAD does not descend from does not count", (t) => {
  const repo = repository(t, { tag: "" });
  repo.git("checkout", "-q", "-b", "other");
  repo.commit("v0.0.1");
  repo.git("checkout", "-q", "main");
  passes(repo.check(), "no release tag");
});

test("a shallow clone is refused: it hides the releases", (t) => {
  const repo = repository(t);
  repo.commit();
  const clone = path.join(repo.dir, "clone");
  repo.git("clone", "-q", "--depth", "1", `file://${repo.dir}`, clone);
  refuses(repo.check(clone), "shallow");
});

test("a contract that cannot be read fails, and is not taken for one without changes", (t) => {
  const repo = repository(t);
  for (const text of ["", "paths:\n  - [\n", RELEASED.replaceAll("WSMessage", "Message")]) {
    repo.write(text);
    assert.notEqual(repo.check().status, 0, text);
  }
  const outside = path.join(repo.dir, "outside.yaml");
  writeFileSync(outside, "{type: object}");
  repo.write(changed(["note: {type: string}", `note: {$ref: "${outside}"}`]));
  refuses(repo.check(), "could not compare");
});

test("a missing or unusable oasdiff is said to be that, and not a broken contract", (t) => {
  const repo = repository(t);
  const check = (PATH) => spawnSync("sh", [SCRIPT], { cwd: repo.dir, env: { ...env, PATH }, encoding: "utf8" });
  const without = process.env.PATH.split(path.delimiter).filter((dir) => !existsSync(path.join(dir, "oasdiff")));
  // A shim of mise that finds no version for the folder exits with 1, as oasdiff does for a broken contract.
  const shims = path.join(repo.dir, "shims");
  mkdirSync(shims);
  writeFileSync(path.join(shims, "oasdiff"), "#!/bin/sh\nexit 1\n", { mode: 0o755 });
  for (const PATH of [without.join(path.delimiter), [shims, ...without].join(path.delimiter)]) {
    const result = check(PATH);
    refuses(result, "oasdiff is not available", "mise run lint:contract");
    assert.ok(!result.stderr.includes("break"), result.stderr);
  }
});

test("the ci workflow runs the check on a whole clone", () => {
  const workflow = readFileSync(path.join(HERE, "../workflows/ci.yml"), "utf8");
  const job = workflow.split(/^ {2}(?=[\w-]+:$)/m).find((part) => part.includes("mise run lint:contract"));
  assert.match(job ?? "", /fetch-depth: 0/);
});
