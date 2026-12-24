// Fails when a merged Android manifest asks for other permissions than the ones named. The merger writes an element with
// a second attribute over several lines, so the file is read as a whole.
//
// Run it locally:  node .github/scripts/android-permissions.mjs <AndroidManifest.xml> <permission>...
import { readFileSync } from "node:fs";

const [file, ...expected] = process.argv.slice(2);
const manifest = readFileSync(file, "utf8").replace(/<!--[\s\S]*?-->/g, "");

// <uses-permission> and <uses-permission-sdk-23>. XML allows ">" in a value, and both kinds of quotes.
const elements = manifest.match(/<uses-permission/g) ?? [];
const asked = [...manifest.matchAll(/<uses-permission[\w-]*((?:\s+[\w:.-]+\s*=\s*(?:"[^"]*"|'[^']*'))*)\s*\/?>/g)]
  .map(([, attributes]) => attributes.match(/\sandroid:name\s*=\s*(?:"([^"]+)"|'([^']+)')/))
  .filter(Boolean)
  .map(([, double, single]) => double ?? single)
  .sort();

console.log(asked.join("\n"));
if (asked.length !== elements.length) {
  console.error(`${elements.length} elements ask for a permission, but ${asked.length} could be read`);
  process.exit(1);
}
if (JSON.stringify(asked) !== JSON.stringify(expected.sort())) {
  console.error(`expected:\n${expected.join("\n")}`);
  process.exit(1);
}
