import { detectLanguage, matchBrowserLanguage, readStoredLanguage, storageKey, writeStoredLanguage } from "./languages";

function browserLanguages(list: string[]) {
  vi.spyOn(navigator, "languages", "get").mockReturnValue(list);
}

afterEach(() => {
  vi.restoreAllMocks();
});

describe("matchBrowserLanguage", () => {
  test("takes the first offered language in the person's order", () => {
    expect(matchBrowserLanguage(["de-DE", "fr-CA", "es"])).toBe("fr");
  });
  test("ignores region and case", () => {
    expect(matchBrowserLanguage(["ES-mx"])).toBe("es");
    expect(matchBrowserLanguage(["en_GB"])).toBe("en");
  });
  test("is null when nothing matches", () => {
    expect(matchBrowserLanguage(["de", "ja"])).toBeNull();
    expect(matchBrowserLanguage([])).toBeNull();
  });
});

describe("detectLanguage", () => {
  test("uses the saved choice before the browser's languages", () => {
    browserLanguages(["fr-FR"]);
    window.localStorage.setItem(storageKey, "es");
    expect(detectLanguage()).toBe("es");
  });
  test("uses the best match among the browser's languages when nothing is saved", () => {
    browserLanguages(["de", "es-AR", "fr"]);
    expect(detectLanguage()).toBe("es");
  });
  test("falls back to English", () => {
    browserLanguages(["de", "ja"]);
    expect(detectLanguage()).toBe("en");
  });
  test("ignores a saved value that is not an offered language", () => {
    browserLanguages(["fr"]);
    window.localStorage.setItem(storageKey, "klingon");
    expect(detectLanguage()).toBe("fr");
  });
});

describe("persistence", () => {
  test("writes then reads the choice", () => {
    expect(writeStoredLanguage("fr")).toBe(true);
    expect(window.localStorage.getItem(storageKey)).toBe("fr");
    expect(readStoredLanguage()).toBe("fr");
  });
  test("does not throw when storage is unavailable", () => {
    vi.spyOn(Storage.prototype, "getItem").mockImplementation(() => {
      throw new DOMException("blocked", "SecurityError");
    });
    vi.spyOn(Storage.prototype, "setItem").mockImplementation(() => {
      throw new DOMException("full", "QuotaExceededError");
    });
    expect(readStoredLanguage()).toBeNull();
    expect(writeStoredLanguage("es")).toBe(false);
    browserLanguages(["es"]);
    expect(detectLanguage()).toBe("es");
  });
});
