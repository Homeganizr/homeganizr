import { createMember, expect, test } from "./support";

const longName = "Wolfeschlegelsteinhausenbergerdorff-Wolfeschlegelsteinhausenbergerdorff Wolfesch";
const unbroken = "W".repeat(80);

test.describe("a long member name at 1280px", () => {
  test.use({ viewport: { width: 1280, height: 800 } });
  for (const [label, name] of [["80 characters", longName], ["one unbroken word", unbroken]] as const) {
    test(`the rail keeps the colour marker square and ends the name in an ellipsis (${label})`, async ({ page, context }) => {
      await createMember(context.request, { name });
      await page.goto("/now");
      const rail = page.getByRole("banner");
      const marker = rail.locator("[data-colour]");
      await expect(marker).toBeVisible();
      const box = await marker.boundingBox();
      expect(Math.round(box!.width)).toBe(32);
      expect(Math.round(box!.height)).toBe(32);
      const shown = rail.locator("b", { hasText: name.slice(0, 10) });
      await expect(shown).toHaveAttribute("title", name);
      const cut = await shown.evaluate((el) => ({ style: getComputedStyle(el).textOverflow, clipped: el.scrollWidth > el.clientWidth }));
      expect(cut).toEqual({ style: "ellipsis", clipped: true });
      expect((await page.evaluate(() => document.documentElement.scrollWidth)) <= 1280).toBe(true);
    });
  }
});

test.describe("a long member name at 375px", () => {
  test.use({ viewport: { width: 375, height: 812 } });
  for (const [label, name] of [["80 characters", longName], ["one unbroken word", unbroken]] as const) {
    test(`the House screen shows the whole name without a sideways scroll (${label})`, async ({ page, context }) => {
      await createMember(context.request, { name });
      await page.goto("/house");
      await expect(page.getByRole("heading", { level: 1, name: "House" })).toBeVisible();
      await expect(page.getByText(name.slice(0, 10)).last()).toBeVisible();
      expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(375);
    });
  }
});

for (const [reported, city, current] of [["Europe/Kiev", "Kyiv", "Europe/Kyiv"], ["Asia/Calcutta", "Kolkata", "Asia/Kolkata"]] as const) {
  test.describe(`a browser reporting ${reported}`, () => {
    test.use({ timezoneId: reported });
    test(`the line says ${city} and the household is made in ${current}`, async ({ page }) => {
      await page.goto("/create");
      await expect(page.getByText(`Your days follow ${city}`)).toBeVisible();
      await page.getByLabel("Your name").fill("Sam");
      await page.getByLabel("Email", { exact: true }).fill(`zone-${Date.now()}-${Math.random().toString(36).slice(2)}@example.com`);
      await page.getByLabel("Password", { exact: true }).fill("correct horse battery");
      await page.getByRole("button", { name: "Create household" }).click();
      await expect(page.getByRole("heading", { level: 1, name: "Now" })).toBeVisible();
      const me = (await (await page.request.get("/api/v1/me")).json()) as { household: { time_zone: string } };
      expect(me.household.time_zone).toBe(current);
    });
  });
}
