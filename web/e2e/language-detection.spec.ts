import { readFileSync } from "node:fs";
import { expect, test, type Page } from "@playwright/test";

type Catalogue = { screens?: { house?: { title?: string }; signin?: { title?: string } } };
const catalogue = (language: string) => JSON.parse(readFileSync(new URL(`../src/locales/${language}.json`, import.meta.url), "utf8")) as Catalogue;

// Headings are read from the catalogue files, so these specs do not change when a translation does.
// A language whose catalogue lacks a text shows the English one.
const houseTitle = (language: "en" | "fr" | "es") => catalogue(language).screens?.house?.title ?? catalogue("en").screens!.house!.title!;

const lang = (page: Page) => page.locator("html");
const chooseLanguage = (page: Page, name: string) => page.getByRole("radio", { name }).check({ force: true });

test.describe("first visit, read from the browser", () => {
  test.use({ viewport: { width: 375, height: 812 } });

  test.describe("a French Canadian browser", () => {
    test.use({ locale: "fr-CA" });
    test("the screen, its heading and the tab title are French, and the language control shows it", async ({ page }) => {
      await page.goto("/house");
      await expect(lang(page)).toHaveAttribute("lang", "fr");
      await expect(page.getByRole("heading", { level: 1 })).toHaveText(houseTitle("fr"));
      await expect(page).toHaveTitle(new RegExp(`^${houseTitle("fr")} · Homeganizr$`));
      await expect(page.getByRole("radio", { name: "Français" })).toBeChecked();
    });
  });

  test.describe("a Mexican Spanish browser", () => {
    test.use({ locale: "es-MX" });
    test("the screen, its heading and the tab title are Spanish", async ({ page }) => {
      await page.goto("/house");
      await expect(lang(page)).toHaveAttribute("lang", "es");
      await expect(page.getByRole("heading", { level: 1 })).toHaveText(houseTitle("es"));
      await expect(page).toHaveTitle(new RegExp(`^${houseTitle("es")} · Homeganizr$`));
      await expect(page.getByRole("radio", { name: "Español" })).toBeChecked();
    });
  });

  test.describe("a German browser", () => {
    test.use({ locale: "de-DE" });
    test("is shown English everywhere", async ({ page }) => {
      await page.goto("/house");
      await expect(lang(page)).toHaveAttribute("lang", "en");
      await expect(page.getByRole("heading", { level: 1 })).toHaveText(houseTitle("en"));
      await expect(page.getByRole("radio", { name: "English" })).toBeChecked();
    });
  });

  test.describe("a browser whose first language is not offered but whose second is", () => {
    test.use({ locale: "pt-BR" });
    test("uses the second language", async ({ page }) => {
      await page.addInitScript(() => Object.defineProperty(navigator, "languages", { get: () => ["pt-BR", "es-AR", "en"] }));
      await page.goto("/house");
      await expect(lang(page)).toHaveAttribute("lang", "es");
    });
  });
});

test.describe("the choice, once made", () => {
  test.use({ viewport: { width: 375, height: 812 }, locale: "en-US" });

  test("made on the sign-in screen, it is kept after a reload and in a new tab, and the House screen shows it", async ({ page, context }) => {
    await page.goto("/signin");
    await chooseLanguage(page, "Français");
    await expect(lang(page)).toHaveAttribute("lang", "fr");

    await page.reload();
    await expect(lang(page)).toHaveAttribute("lang", "fr");
    await expect(page.getByRole("radio", { name: "Français" })).toBeChecked();

    const other = await context.newPage();
    await other.goto("/house");
    await expect(lang(other)).toHaveAttribute("lang", "fr");
    await expect(other.getByRole("heading", { level: 1 })).toHaveText(houseTitle("fr"));
    await expect(other.getByRole("radio", { name: "Français" })).toBeChecked();
  });

  test("beats the browser's language on the next visit", async ({ browser }) => {
    const context = await browser.newContext({ locale: "fr-FR", viewport: { width: 375, height: 812 } });
    const page = await context.newPage();
    await page.goto("/house");
    await expect(lang(page)).toHaveAttribute("lang", "fr");
    await chooseLanguage(page, "English");
    await page.reload();
    await expect(lang(page)).toHaveAttribute("lang", "en");
    await expect(page.getByRole("heading", { level: 1 })).toHaveText(houseTitle("en"));
    await context.close();
  });
});

test.describe("storage the browser refuses", () => {
  test.use({ viewport: { width: 375, height: 812 }, locale: "fr-FR" });

  test("the app still opens in the browser's language and the control still switches it", async ({ page }) => {
    const failures: string[] = [];
    page.on("pageerror", (error) => failures.push(error.message));
    await page.addInitScript(() => {
      const refuse = () => {
        throw new DOMException("blocked", "SecurityError");
      };
      Object.defineProperty(window, "localStorage", { get: refuse });
      Object.defineProperty(window, "sessionStorage", { get: refuse });
    });
    await page.goto("/house");
    await expect(lang(page)).toHaveAttribute("lang", "fr");
    await expect(page.getByRole("heading", { level: 1 })).toHaveText(houseTitle("fr"));

    await chooseLanguage(page, "Español");
    await expect(lang(page)).toHaveAttribute("lang", "es");
    await expect(page.getByRole("heading", { level: 1 })).toHaveText(houseTitle("es"));
    expect(failures).toEqual([]);
  });
});
