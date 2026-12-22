import { cssTimeMs, motionMs } from "./cssTime";

describe("cssTimeMs", () => {
  test.each([
    ["6000ms", 6000],
    ["260ms", 260],
    ["70ms", 70],
    ["6s", 6000],
    [".26s", 260],
    ["0.26s", 260],
    [".11s", 110],
    ["  6s ", 6000],
    ["\n 260ms\t", 260],
    ["6S", 6000],
    ["6000MS", 6000],
    ["1.5s", 1500],
    ["6000", 6000], // a bare number is milliseconds
    ["0", 0],
    ["0s", 0],
  ])("%j is %d milliseconds", (text, ms) => {
    expect(cssTimeMs(text)).toBe(ms);
  });

  test.each(["", "   ", "fast", "6m", "ms", "s", "6 s", "6sec", "NaN", "Infinity", "6s 7s", "1e999s"])(
    "%j is not a time",
    (text) => {
      expect(cssTimeMs(text)).toBeNull();
    },
  );
});

describe("motionMs", () => {
  const root = document.documentElement;
  afterEach(() => root.style.removeProperty("--motion-test"));

  test.each([
    ["6s", 6000],
    [" .26s ", 260],
    ["6000ms", 6000],
  ])("reads %j from the page as %d milliseconds", (text, ms) => {
    root.style.setProperty("--motion-test", text);
    expect(motionMs("--motion-test", 1)).toBe(ms);
  });

  test.each([undefined, "", "soon", "0s", "0ms", "-2s"])(
    "gives the fallback for %j: missing, unreadable or not above zero",
    (text) => {
      if (text !== undefined) root.style.setProperty("--motion-test", text);
      expect(motionMs("--motion-test", 6000)).toBe(6000);
    },
  );
});
