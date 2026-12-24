// The image is built with the versions of Go and Flutter that mise.toml names, so that a release is made with the tools that CI tested.
// The Dockerfile itself checks that the Flutter commit it names is the one of that version's tag.
// Run: mise run test:scripts
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const REPO = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..", "..");
const read = (file) => fs.readFileSync(path.join(REPO, file), "utf8");
const all = (text, pattern) => [...text.matchAll(pattern)].map((m) => m[1]);

const dockerfile = read("backend/Dockerfile");
const mise = (tool) => all(read("mise.toml"), new RegExp(`^${tool} = "([^"]+)"$`, "gm"))[0];

test("Dockerfile: Go is the version of mise.toml", () => {
  assert.deepEqual(all(dockerfile, /^FROM (?:--platform=\S+ )?golang:([\d.]+)/gm), [mise("go")]);
});

test("Dockerfile: Flutter is the version of mise.toml, at a full commit", () => {
  assert.deepEqual(all(dockerfile, /^ENV FLUTTER_VERSION=(\S+)$/gm), [mise("flutter")]);
  assert.equal(all(dockerfile, /^ENV FLUTTER_COMMIT=([0-9a-f]{40})$/gm).length, 1);
});
