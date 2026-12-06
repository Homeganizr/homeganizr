import { createInstance } from "i18next";
import { formatLongDate, formatNumber, formatShortDate, formatWeekday, parseDay } from "./format";

const wednesday = new Date(2026, 11, 2);
const first = new Date(2026, 2, 1); // a Sunday, the 1st
const saturday = new Date(2026, 11, 12);

describe("formatters follow the language", () => {
  test("long date equals the server's", () => {
    expect(formatLongDate("en", saturday)).toBe("Saturday 12 December 2026");
    expect(formatLongDate("fr", saturday)).toBe("samedi 12 décembre 2026");
    expect(formatLongDate("fr", first)).toBe("dimanche 1er mars 2026");
    expect(formatLongDate("es", saturday)).toBe("sábado 12 de diciembre de 2026");
  });
  test("long date, the 1st and a mid-month day", () => {
    expect(formatLongDate("en", first)).toBe("Sunday 1 March 2026");
    expect(formatLongDate("en", wednesday)).toBe("Wednesday 2 December 2026");
    expect(formatLongDate("fr", wednesday)).toBe("mercredi 2 décembre 2026");
    expect(formatLongDate("es", first)).toBe("domingo 1 de marzo de 2026");
    expect(formatLongDate("es", wednesday)).toBe("miércoles 2 de diciembre de 2026");
  });
  test("short date is day first, with no comma", () => {
    expect(formatShortDate("en", new Date(2026, 10, 29))).toBe("Sun 29 Nov");
    expect(formatShortDate("en", new Date(2026, 8, 9))).toBe("Wed 9 Sep");
    expect(formatShortDate("en", wednesday)).toBe("Wed 2 Dec");
    expect(formatShortDate("fr", wednesday)).toBe("mer. 2 déc.");
    expect(formatShortDate("fr", first)).toBe("dim. 1er mars");
    expect(formatShortDate("es", wednesday)).toBe("mié 2 dic");
    expect(formatShortDate("es", first)).toBe("dom 1 mar");
  });
  test("short date says its year when it is not in the current year, in every language", () => {
    expect(formatShortDate("en", wednesday, 2026)).toBe("Wed 2 Dec");
    expect(formatShortDate("en", new Date(2027, 0, 1), 2026)).toBe("Fri 1 Jan 2027");
    expect(formatShortDate("en", new Date(2025, 11, 30), 2026)).toBe("Tue 30 Dec 2025");
    expect(formatShortDate("fr", new Date(2027, 0, 1), 2026)).toBe("ven. 1er janv. 2027");
    expect(formatShortDate("es", new Date(2027, 0, 1), 2026)).toBe("vie 1 ene 2027");
  });
  test("weekday", () => {
    expect(formatWeekday("en", wednesday)).toBe("Wednesday");
    expect(formatWeekday("fr", wednesday)).toBe("mercredi");
    expect(formatWeekday("es", wednesday)).toBe("miércoles");
  });
  test("number", () => {
    // French groups with a narrow no-break space and uses a decimal comma
    expect(formatNumber("en", 1234567.5)).toBe("1,234,567.5");
    expect(formatNumber("fr", 1234567.5)).toBe("1 234 567,5");
    expect(formatNumber("es", 1234567.5)).toBe("1.234.567,5");
  });
});

describe("plural keys", () => {
  // The app's catalogues use i18next's plural suffixes; the form chosen follows each language's own rules (Intl.PluralRules).
  const resources = {
    en: { translation: { seconds_one: "{{count}} second", seconds_other: "{{count}} seconds" } },
    fr: { translation: { seconds_one: "{{count}} seconde", seconds_many: "{{count}} de secondes", seconds_other: "{{count}} secondes" } },
  };
  const i18n = createInstance();
  // This instance has its own keys, not the app's, so the app's typed keys do not apply.
  const t = (key: string, options: { count: number }) => (i18n.t as (key: string, options: object) => string)(key, options);
  beforeAll(async () => {
    await i18n.init({ resources, lng: "en", fallbackLng: "en", initAsync: false });
  });

  test("English has one and other", () => {
    expect(t("seconds", { count: 1 })).toBe("1 second");
    expect(t("seconds", { count: 6 })).toBe("6 seconds");
  });
  test("French has one, many and other; zero and 1.5 are singular", async () => {
    await i18n.changeLanguage("fr");
    expect(t("seconds", { count: 0 })).toBe("0 seconde");
    expect(t("seconds", { count: 1.5 })).toBe("1.5 seconde");
    expect(t("seconds", { count: 6 })).toBe("6 secondes");
    expect(t("seconds", { count: 1_000_000 })).toBe("1000000 de secondes");
  });
});

describe("a day as the server writes it", () => {
  test("is that day in the local calendar, whatever the time zone", () => {
    expect(parseDay("2026-12-12").getTime()).toBe(saturday.getTime());
    expect(formatShortDate("en", parseDay("2026-12-02"))).toBe("Wed 2 Dec");
    expect(formatShortDate("fr", parseDay("2026-03-01"))).toMatch(/^dim\.? 1er mars?\.?$/);
  });
});
