// Tests of android-permissions.mjs, which the `app-android` job of the ci workflow runs on the merged manifest.
// Run: mise run test:scripts
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const SCRIPT = path.join(path.dirname(fileURLToPath(import.meta.url)), "android-permissions.mjs");
const CAMERA = '<uses-permission android:name="android.permission.CAMERA" />';

/** Whether a manifest with these elements asks for the camera and nothing else. */
function passes(...elements) {
  const folder = mkdtempSync(path.join(tmpdir(), "manifest-"));
  try {
    const file = path.join(folder, "AndroidManifest.xml");
    writeFileSync(file, `<?xml version="1.0"?>\n<manifest>\n    ${elements.join("\n    ")}\n    <application />\n</manifest>\n`);
    return spawnSync(process.execPath, [SCRIPT, file, "android.permission.CAMERA"]).status === 0;
  } finally {
    rmSync(folder, { recursive: true });
  }
}

test("the expected permissions pass, however they are written", () => {
  assert.equal(passes(CAMERA), true);
  assert.equal(passes("<uses-permission\n        android:name='android.permission.CAMERA'\n        android:maxSdkVersion=\"28\" />"), true);
  assert.equal(passes(CAMERA, '<!-- <uses-permission android:name="x" /> -->', '<uses-feature android:name="x" />'), true);
});

test("one that a package brought fails", () => {
  for (const added of [
    '<uses-permission android:name="x" />',
    '<uses-permission\n        android:name="android.permission.WRITE_EXTERNAL_STORAGE"\n        android:maxSdkVersion="28" />',
    '<uses-permission\n        android:maxSdkVersion="28"\n        android:name="x" />',
    '<uses-permission-sdk-23 android:name="x" />',
    '<uses-permission android:label=">" android:name="x"></uses-permission>',
  ]) {
    assert.equal(passes(CAMERA, added), false, added);
  }
});

test("an element that cannot be read, or a missing one, fails", () => {
  assert.equal(passes(CAMERA, "<uses-permission />"), false);
  assert.equal(passes(CAMERA, "<uses-permission android:name=x />"), false);
  assert.equal(passes(), false);
});
