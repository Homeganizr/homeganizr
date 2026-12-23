/**
 * On a phone the Save and Cancel keys of the task editor and of the item form are pinned to the foot of the screen.
 * Whatever takes focus must be wholly in view above them, by keyboard and by touch.
 */
import type { APIRequestContext, Page } from "@playwright/test";
import { expect } from "./support";
import { createPath } from "./places";
import { plainPicture, red } from "./pictures";
import { createRepeating, createRoom, signedIn } from "./tasks";

const sizes = [
  { width: 320, height: 568 },
  { width: 360, height: 640 },
  { width: 375, height: 667 },
];
const languages = ["en", "fr", "es"] as const;

/**
 * What hides the focused control, or null when nothing does: points just inside its edges must be on screen and hit
 * the control itself (or its label, for a control drawn by its label).
 */
const hidden = (page: Page) =>
  page.evaluate(async () => {
    await new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(resolve)));
    const focused = document.activeElement as HTMLElement | null;
    if (!focused || focused === document.body || focused.tagName === "MAIN") return null;
    // A radio or a switch that is visually hidden is drawn by its label.
    const small = focused.getBoundingClientRect().width < 8 || getComputedStyle(focused).opacity === "0";
    const drawn = small ? ((focused as HTMLInputElement).labels?.[0] ?? focused) : focused;
    const box = drawn.getBoundingClientRect();
    const x = box.left + box.width / 2;
    const points = [
      [x, box.top + 3],
      [x, box.top + box.height / 2],
      [x, box.bottom - 3],
    ];
    for (const [px, py] of points) {
      const at = document.elementFromPoint(px!, py!);
      if (at && (drawn.contains(at) || focused.contains(at))) continue;
      const name = focused.getAttribute("aria-label") ?? focused.textContent?.trim() ?? "";
      return `${focused.tagName.toLowerCase()} "${name || focused.getAttribute("id")}" at ${Math.round(box.top)}-${Math.round(box.bottom)} is behind ${at ? `${at.tagName.toLowerCase()}.${at.className}` : "the edge of the screen"}`;
    }
    return null;
  });

/** Every control the keyboard reaches, forwards then backwards. */
async function tabThrough(page: Page, key: "Tab" | "Shift+Tab", faults: string[]) {
  const seen = new Set<string>();
  for (let step = 0; step < 120; step += 1) {
    await page.keyboard.press(key);
    const id = await page.evaluate(() => {
      const element = document.activeElement as (HTMLElement & { walked?: number }) | null;
      if (!element || element === document.body) return "body";
      element.walked ??= Math.random();
      return String(element.walked);
    });
    if (id === "body" || (seen.has(id) && [...seen][0] === id)) break;
    seen.add(id);
    const fault = await hidden(page);
    if (fault && !faults.includes(fault)) faults.push(fault);
  }
  expect(seen.size).toBeGreaterThan(5);
}

/**
 * Every control tapped while the pinned keys hide its lower half: the part that shows is tapped, and whatever has the
 * focus afterwards must be wholly in view.
 */
async function tapThrough(page: Page, faults: string[]) {
  const controls = page.locator("main :is(input:not([type=hidden]), textarea, select, button, a[href])");
  for (let index = 0; index < (await controls.count()); index += 1) {
    const point = await controls.nth(index).evaluate((element) => {
      if (element.closest("[class*=actions]") || element.closest("dialog, [role=dialog]")) return null;
      const small = element.getBoundingClientRect().width < 8 || getComputedStyle(element).opacity === "0";
      const drawn = small ? ((element as HTMLInputElement).labels?.[0] ?? element) : element;
      // Keys that open something or change the page are not for this walk.
      if (element.matches("a, [aria-haspopup], button")) return null;
      const keys = [...document.querySelectorAll("main [class*=actions]")].find(
        (node) => getComputedStyle(node).position === "fixed",
      );
      const top = keys?.getBoundingClientRect().top ?? innerHeight;
      (document.activeElement as HTMLElement | null)?.blur();
      const box = drawn.getBoundingClientRect();
      scrollBy(0, box.top + box.height / 2 - top);
      const now = drawn.getBoundingClientRect();
      const x = now.left + Math.min(now.width / 2, 40);
      const y = now.top + now.height / 4;
      const at = document.elementFromPoint(x, y);
      return at && drawn.contains(at) ? { x, y } : null;
    });
    if (!point) continue;
    await page.touchscreen.tap(point.x, point.y);
    const fault = await hidden(page);
    if (fault && !faults.includes(`touch: ${fault}`)) faults.push(`touch: ${fault}`);
  }
}

async function createItem(request: APIRequestContext, placeId: string) {
  const response = await request.post("/api/v1/items", {
    data: { place_id: placeId, name: "Flour", quantity: 2, minimum: 1, expires_on: "2030-01-01" },
  });
  expect(response.status(), await response.text()).toBe(201);
  return (await response.json()) as { id: string };
}

for (const viewport of sizes) {
  signedIn.describe(`pinned keys at ${viewport.width}px`, () => {
    signedIn.use({ viewport, hasTouch: true });

    signedIn("the picture key and its note stay in view once a file is chosen", async ({ page }) => {
      await page.goto("/things/items/new");
      const key = page.getByRole("button", { name: /^Choose a file/ });
      const choose = async (file: { name: string; mimeType: string; buffer: Buffer }) => {
        const chooser = page.waitForEvent("filechooser");
        await key.press("Enter");
        await (await chooser).setFiles(file);
      };
      await expect(key).toBeVisible();

      await choose({ name: "flour.png", mimeType: "image/png", buffer: await plainPicture(page, red) });
      await expect(page.getByRole("img")).toBeVisible();
      await expect(key).toBeFocused();
      await expect.poll(() => hidden(page)).toBeNull();

      await choose({ name: "flour.txt", mimeType: "text/plain", buffer: Buffer.from("flour") });
      const note = page.getByText("A picture has to be a JPEG, PNG or WebP");
      await expect(note).toBeVisible();
      await expect.poll(() => hidden(page)).toBeNull();
      const keysTop = (await page.getByRole("button", { name: "Save", exact: true }).boundingBox())!.y;
      await expect
        .poll(async () => (await note.boundingBox())!.y + (await note.boundingBox())!.height)
        .toBeLessThan(keysTop);
    });

    for (const language of languages) {
      signedIn(`every control that takes focus is in view, in ${language}`, async ({ page, context }) => {
        signedIn.setTimeout(120_000);
        const saved = await context.request.patch("/api/v1/me", {
          data: { language },
          headers: { "Sec-Fetch-Site": "same-origin" },
        });
        expect(saved.status(), await saved.text()).toBe(200);
        await createRoom(context.request, "Kitchen");
        const task = await createRepeating(context.request, { title: "Water the plants" });
        const [garage] = await createPath(context.request, ["Garage", "Top shelf"]);
        const item = await createItem(context.request, garage!);

        const faults: string[] = [];
        for (const path of ["/tasks/new", `/tasks/${task.id}`, `/things/items/${item.id}`]) {
          await page.goto(path);
          await expect(page.locator("main form")).toBeVisible();
          await page.waitForLoadState("networkidle").catch(() => undefined);
          const here: string[] = [];
          await tabThrough(page, "Tab", here);
          await tabThrough(page, "Shift+Tab", here);
          await tapThrough(page, here);
          faults.push(...here.map((fault) => `${path.replace(/[0-9a-f-]{36}/, "…")}: ${fault}`));
        }

        // The place picker, from the task editor: its keys sit under its list.
        await page.goto("/tasks/new");
        await page.locator("main [aria-haspopup=dialog]").click();
        await expect(page.getByRole("dialog")).toBeVisible();
        const inPicker: string[] = [];
        await tabThrough(page, "Tab", inPicker);
        faults.push(...inPicker.map((fault) => `picker: ${fault}`));

        expect(faults).toEqual([]);
      });
    }
  });
}
