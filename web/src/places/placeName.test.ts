import { badLength, cleanName, nameLength } from "./placeName";

const composed = "é"; // é as one character
const decomposed = "é"; // e followed by a combining acute accent

test("a name is trimmed, then composed, then counted in characters", () => {
  expect(cleanName(`  ${decomposed}cole  `)).toBe(`${composed}cole`);
  expect(nameLength(decomposed.repeat(40))).toBe(40);
  expect(nameLength(composed.repeat(40))).toBe(40);
  expect(nameLength("🏠".repeat(40))).toBe(40);
});

test("1 to 40 characters is a good length, whichever way the accents were typed", () => {
  expect(badLength(decomposed.repeat(40))).toBe(false);
  expect(badLength(composed.repeat(40))).toBe(false);
  expect(badLength(decomposed.repeat(41))).toBe(true);
  expect(badLength(composed.repeat(41))).toBe(true);
  expect(badLength("   ")).toBe(true);
  expect(badLength(" a ")).toBe(false);
});
