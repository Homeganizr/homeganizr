import { expect, test, type Page } from "@playwright/test";

const phone = { width: 375, height: 812 };
const computer = { width: 1280, height: 800 };

const heading = (page: Page, name: string) => expect(page.getByRole("heading", { level: 1, name })).toBeVisible();

test.describe("navigation at 375px", () => {
  test.use({ viewport: phone });

  test("bottom bar, House in the top bar, magenta Add key", async ({ page }) => {
    await page.goto("/");
    await heading(page, "Now");
    const bar = page.getByRole("navigation", { name: "Main" });
    await expect(bar).toBeVisible();
    // the bar sits at the bottom of the viewport
    const box = await bar.boundingBox();
    expect(box!.y + box!.height).toBeGreaterThan(phone.height - 2);
    await expect(bar.getByRole("link", { name: "Now" })).toHaveAttribute("aria-current", "page");

    await bar.getByRole("link", { name: "Upcoming" }).click();
    await heading(page, "Upcoming");
    await bar.getByRole("link", { name: "All tasks" }).click();
    await heading(page, "All tasks");

    // House is not in the bar on the phone; it is in the top bar
    await expect(bar.getByRole("link", { name: "House" })).toBeHidden();
    await page.getByRole("banner").getByRole("link", { name: "House" }).click();
    await heading(page, "House");
    await expect(page.getByRole("banner").getByRole("link", { name: "House" })).toHaveAttribute("aria-current", "page");

    await bar.getByRole("link", { name: "Add task" }).click();
    await heading(page, "New task");
  });
});

test.describe("navigation at 1280px", () => {
  test.use({ viewport: computer });

  test("left rail with four keys, Add task in the page header", async ({ page }) => {
    await page.goto("/");
    await heading(page, "Now");
    const rail = page.getByRole("navigation", { name: "Main" });
    const box = await rail.boundingBox();
    expect(box!.x).toBeLessThan(40); // on the left
    expect(box!.width).toBeLessThan(300);
    // no bottom bar Add key on the computer
    await expect(rail.getByRole("link", { name: "Add task" })).toBeHidden();

    for (const name of ["Upcoming", "All tasks", "House", "Now"]) {
      await rail.getByRole("link", { name }).click();
      await heading(page, name);
      await expect(rail.getByRole("link", { name })).toHaveAttribute("aria-current", "page");
    }
    await page.getByRole("link", { name: "Add task" }).click();
    await heading(page, "New task");
  });
});

test.describe("keys", () => {
  test.use({ viewport: computer });

  test("the primary button face moves down and its slab collapses on mouse down, and returns on release", async ({ page }) => {
    await page.goto("/components");
    const key = page.locator("#buttons").getByRole("button", { name: "Save task" }).first();
    await key.scrollIntoViewIfNeeded();
    const slab = () => key.evaluate((el) => getComputedStyle(el).boxShadow);
    const y = async () => (await key.boundingBox())!.y;

    // park the pointer elsewhere so the rest state is measured, not hover
    await page.mouse.move(5, 5);
    await expect.poll(slab).toContain("4px 4px 0px 0px");
    const restY = await y();

    const b = (await key.boundingBox())!;
    await page.mouse.move(b.x + b.width / 2, b.y + b.height / 2);
    await page.mouse.down();
    await expect.poll(y).toBeCloseTo(restY + 4, 0);
    await expect.poll(slab).toMatch(/0px 0px 0px 0px/);
    expect(await slab()).not.toContain("4px 4px 0px 0px");

    await page.mouse.up();
    await page.mouse.move(5, 5);
    await expect.poll(y).toBeCloseTo(restY, 0);
    await expect.poll(slab).toContain("4px 4px 0px 0px");
  });

  test("Tab shows the yellow focus ring", async ({ page }) => {
    await page.goto("/now");
    await page.keyboard.press("Tab");
    const ring = await page.evaluate(() => {
      const s = getComputedStyle(document.activeElement!);
      return { style: s.outlineStyle, width: s.outlineWidth, color: s.outlineColor };
    });
    expect(ring.style).toBe("solid");
    expect(ring.width).toBe("3px");
    expect(ring.color).toBe("rgb(255, 227, 69)");
  });

  test("reduced motion makes the press instant", async ({ page }) => {
    await page.emulateMedia({ reducedMotion: "reduce" });
    await page.goto("/components");
    const key = page.locator("#buttons").getByRole("button", { name: "Save task" }).first();
    const duration = await key.evaluate((el) => getComputedStyle(el).transitionDuration);
    expect(parseFloat(duration)).toBeLessThan(0.001);
  });
});

test.describe("dialog", () => {
  test.use({ viewport: computer });

  test("traps focus, closes on Escape and gives focus back", async ({ page }) => {
    await page.goto("/components");
    const opener = page.getByRole("button", { name: "Open it for real" });
    await opener.click();
    const dialog = page.getByRole("dialog", { name: "Delete this task?" });
    await expect(dialog).toBeVisible();
    await expect(dialog.getByRole("button", { name: "Keep it" })).toBeFocused();

    for (let i = 0; i < 6; i++) {
      await page.keyboard.press("Tab");
      expect(await dialog.evaluate((el) => el.contains(document.activeElement))).toBe(true);
    }
    for (let i = 0; i < 3; i++) {
      await page.keyboard.press("Shift+Tab");
      expect(await dialog.evaluate((el) => el.contains(document.activeElement))).toBe(true);
    }

    await page.keyboard.press("Escape");
    await expect(dialog).toBeHidden();
    await expect(opener).toBeFocused();
  });
});
