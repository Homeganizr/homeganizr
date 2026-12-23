import type { Locator, Page } from "@playwright/test";
import jsQR from "jsqr";
import { createPath } from "./places";
import { createMember, expect, fillSignIn, newBrowserContext, open, submitSignIn, test } from "./support";
import { computer, phone, signedIn } from "./tasks";

const gone = "This place isn't here any more.";

const label = (page: Page) => page.locator("[data-print-label]");

/** Photographs the code as drawn and reads it, as a phone's camera would. */
async function scan(page: Page, code: Locator) {
  const png = (await code.screenshot()).toString("base64");
  const shot = await page.evaluate(async (data) => {
    const image = new Image();
    image.src = `data:image/png;base64,${data}`;
    await image.decode();
    const canvas = document.createElement("canvas");
    canvas.width = image.width;
    canvas.height = image.height;
    const context = canvas.getContext("2d")!;
    context.drawImage(image, 0, 0);
    const { data: pixels } = context.getImageData(0, 0, image.width, image.height);
    return { width: image.width, height: image.height, pixels: Array.from(pixels) };
  }, png);
  return jsQR(new Uint8ClampedArray(shot.pixels), shot.width, shot.height)?.data;
}

/** What is drawn on the page that is neither the label, inside it, nor around it. */
const beside = (page: Page) =>
  page.evaluate(() =>
    [...document.querySelectorAll("body *")]
      .filter((element) => !element.closest("[data-print-label]") && !element.querySelector("[data-print-label]"))
      .filter((element) => element.getClientRects().length > 0 && getComputedStyle(element).visibility !== "hidden")
      .map((element) => `${element.tagName} ${element.textContent?.slice(0, 40)}`),
  );

/**
 * Signs a member in from a sign-in page whose history entry holds `from` as the way back, and says where that led
 * and which requests left for another host.
 */
async function signInWithReturnAddress(page: Page, member: { email: string; password: string }, from: string) {
  const away: string[] = [];
  page.on("request", (request) => {
    if (new URL(request.url()).hostname.endsWith("elsewhere.example")) away.push(request.url());
  });
  await open(page, "/signin", "Welcome home");
  // the history entry's state is where the app keeps the way back; a crafted one is planted and reloaded
  await page.evaluate((target) => history.replaceState({ usr: { from: target }, key: "crafted", idx: 0 }, ""), from);
  await page.reload();
  expect(await page.evaluate(() => (history.state as { usr: { from: string } }).usr.from)).toBe(from);
  await fillSignIn(page, member.email, member.password);
  await submitSignIn(page).click();
  await expect(page).not.toHaveURL(/\/signin$/);
  return away;
}

const overflow = (element: Locator) => element.evaluate((e) => e.scrollWidth - e.clientWidth);

for (const viewport of [phone, computer]) {
  signedIn.describe(`a place's label at ${viewport.width}px`, () => {
    signedIn.use({ viewport });

    signedIn("opens from the place page, scans to its address and prints alone", async ({ page, context }) => {
      const [, , shelf] = await createPath(context.request, ["Kitchen", "Cupboard", "Top shelf"]);
      await open(page, `/things/${shelf}`, "Top shelf");
      await page.getByRole("link", { name: "Print label", exact: true }).click();
      await expect(page.getByRole("heading", { level: 1, name: "Print label" })).toBeVisible();
      await expect(page).toHaveURL(new RegExp(`/things/${shelf}/label$`));
      await expect(label(page).getByRole("heading", { level: 2, name: "Top shelf" })).toBeVisible();
      await expect(label(page).locator("p")).toContainText("Home");
      await expect(label(page).locator("p span")).toHaveText(["Home", "Kitchen", "Cupboard", "Top shelf"]);
      const code = label(page).getByRole("img", { name: "QR code that opens this place" });
      expect(await scan(page, code)).toBe(new URL(`/things/${shelf}`, page.url()).href);

      await page.evaluate(() => {
        (window as unknown as { printed: number }).printed = 0;
        window.print = () => void (window as unknown as { printed: number }).printed++;
      });
      await page.getByRole("button", { name: "Print", exact: true }).click();
      expect(await page.evaluate(() => (window as unknown as { printed: number }).printed)).toBe(1);

      // on screen there is plenty beside it, so the check below is able to fail
      expect((await beside(page)).length).toBeGreaterThan(0);
      await page.emulateMedia({ media: "print" });
      expect(await beside(page)).toEqual([]);
      for (const hidden of ["navigation", "button", "link"] as const)
        await expect(page.getByRole(hidden)).toHaveCount(0);
      await expect(page.getByRole("heading")).toHaveText(["Top shelf"]);
      await expect(label(page)).toBeVisible();
      expect(await scan(page, code)).toBe(new URL(`/things/${shelf}`, page.url()).href);
    });

    signedIn(
      "wraps a path of ten levels of long names, on screen and on one sheet",
      async ({ page, context, browserName }) => {
        // nine places under Home is the deepest a path goes; 40 characters without a space is the longest, hardest name
        const names = Array.from({ length: 9 }, (_, level) => `${level + 1}${"W".repeat(39)}`);
        const ids = await createPath(context.request, names);
        await page.goto(`/things/${ids.at(-1)}/label`);
        await expect(label(page).locator("p span")).toHaveCount(10);
        for (const media of ["screen", "print"] as const) {
          await page.emulateMedia({ media });
          expect(await overflow(label(page)), media).toBeLessThanOrEqual(0);
          expect(await overflow(label(page).locator("p")), media).toBeLessThanOrEqual(0);
          expect(await overflow(label(page).locator("h2")), media).toBeLessThanOrEqual(0);
          expect(
            await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth),
            media,
          ).toBeLessThanOrEqual(0);
        }
        // Playwright makes a PDF only with Chromium: elsewhere the print layout above is what is checked.
        if (browserName !== "chromium") return;
        const pdf = (await page.pdf({ preferCSSPageSize: true })).toString("latin1");
        expect(pdf.match(/\/Type\s*\/Page\b/g)).toHaveLength(1);
      },
    );

    signedIn(
      "a deleted place and another household's place show only that it is gone",
      async ({ page, context, browser, baseURL }) => {
        const [deleted] = await createPath(context.request, ["Attic"]);
        expect((await context.request.delete(`/api/v1/places/${deleted}`)).status()).toBe(204);
        const other = await newBrowserContext(browser, { baseURL });
        try {
          await createMember(other.request, { name: "Ben" });
          const [theirs] = await createPath(other.request, ["Secret vault"]);
          for (const path of [deleted, theirs].flatMap((id) => [`/things/${id}`, `/things/${id}/label`])) {
            await page.goto(path);
            const main = page.getByRole("main");
            await expect(main.getByRole("heading", { level: 1, name: gone })).toBeVisible();
            await expect(main).toHaveText(`${gone}Back to Things`);
            await expect(label(page)).toHaveCount(0);
            await expect(page.locator("body")).not.toContainText(/Secret vault|Attic/);
          }
        } finally {
          await other.close();
        }
      },
    );
  });

  test.describe(`a label scanned by someone signed out at ${viewport.width}px`, () => {
    test.use({ viewport });

    test("shows sign-in only, and signing in lands on the place", async ({ context, browser, baseURL }) => {
      const member = await createMember(context.request);
      const [, shelf] = await createPath(context.request, ["Hidden pantry", "Jam shelf"]);
      const visitor = await newBrowserContext(browser, { viewport, baseURL });
      try {
        const page = await visitor.newPage();
        await page.goto(`/things/${shelf}`);
        await expect(page.getByRole("heading", { level: 1, name: "Welcome home" })).toBeVisible();
        await expect(page).toHaveURL(/\/signin$/);
        await expect(page.locator("body")).not.toContainText(/Hidden pantry|Jam shelf/);
        await expect(page.getByRole("navigation")).toHaveCount(0);
        await fillSignIn(page, member.email, member.password);
        await submitSignIn(page).click();
        await expect(page).toHaveURL(new RegExp(`/things/${shelf}$`));
        await expect(page.getByRole("heading", { level: 1, name: "Jam shelf" })).toBeVisible();
      } finally {
        await visitor.close();
      }
    });

    // the control for the cases below: an address planted the same way is followed when it stays in the app
    test("follows a return address of the app's own", async ({ context, browser, baseURL }) => {
      const member = await createMember(context.request);
      const visitor = await newBrowserContext(browser, { viewport, baseURL });
      try {
        const page = await visitor.newPage();
        const away = await signInWithReturnAddress(page, member, "/things");
        await expect(page.getByRole("heading", { level: 1, name: "Things", exact: true })).toBeVisible();
        expect(new URL(page.url()).pathname).toBe("/things");
        expect(away).toEqual([]);
      } finally {
        await visitor.close();
      }
    });

    for (const from of [
      "https://elsewhere.example/things",
      "//elsewhere.example/things",
      "/\\elsewhere.example/things",
      "/\t/elsewhere.example/things",
      "javascript:alert(1)",
    ]) {
      test(`does not follow the return address ${JSON.stringify(from)}`, async ({ context, browser, baseURL }) => {
        const member = await createMember(context.request);
        const visitor = await newBrowserContext(browser, { viewport, baseURL });
        try {
          const page = await visitor.newPage();
          const away = await signInWithReturnAddress(page, member, from);
          await expect(page.getByRole("heading", { level: 1, name: "Now", exact: true })).toBeVisible();
          expect(new URL(page.url()).pathname).toBe("/now");
          expect(away).toEqual([]);
        } finally {
          await visitor.close();
        }
      });
    }
  });
}
