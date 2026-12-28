import type { Page } from "@playwright/test";
import { addTask, occurrenceOf } from "../support/api";
import { byId, fill, idsFrom, open, press, pressOn, scrollTo } from "../support/app";
import { expect, signedIn as test, sizes } from "../support/test";

/** The words of the steps in the editor, from top to bottom. */
const steps = (page: Page) =>
  page
    .locator('[flt-semantics-identifier^="row.step."]')
    .evaluateAll((rows) =>
      rows
        .sort((a, b) => a.getBoundingClientRect().top - b.getBoundingClientRect().top)
        .map((row) => row.querySelector<HTMLInputElement>("input, textarea")?.value),
    );

/** The name of a control of the step at this place, from 1. */
const at = async (page: Page, place: number, control: string) =>
  `${control}.${(await idsFrom(page, "row.step."))[place - 1]}`;

for (const viewport of sizes) {
  test.describe(`at ${viewport.width}px`, () => {
    test.use({ viewport });

    test("the steps of a task are written, put in order, changed and removed", async ({ page }) => {
      await open(page, "/tasks/new");
      await fill(page, "title", "Clean the coffee machine");
      await scrollTo(page, "field.step.new");
      for (const text of ["Empty the tray", "Rinse the tank", "Wipe it"]) {
        await fill(page, "step.new", text);
        await page.keyboard.press("Enter");
        await expect(byId(page, "field.step.new").locator("input, textarea")).toHaveValue("");
      }
      await expect.poll(() => steps(page)).toEqual(["Empty the tray", "Rinse the tank", "Wipe it"]);
      // One that is only written is saved too.
      await fill(page, "step.new", "Refill");
      await press(page, "button.save");
      await expect(page).toHaveURL("/now");

      const row = page.locator('[flt-semantics-identifier^="row."]');
      await expect(row).toContainText("Steps ticked: 0 of 4");
      await pressOn(page.locator('[flt-semantics-identifier^="link.task."]'));
      await expect(page).toHaveURL(/\/tasks\/[^/]+$/);
      const address = page.url();
      await scrollTo(page, "field.step.new");
      await fill(page, await at(page, 2, "step"), "Rinse the tank twice");
      await press(page, await at(page, 1, "button.step.remove"));
      await expect.poll(() => steps(page)).toEqual(["Rinse the tank twice", "Wipe it", "Refill"]);
      const [first] = await idsFrom(page, "handle.");
      await byId(page, `handle.${first}`).focus();
      await page.keyboard.press("ArrowDown");
      await expect.poll(() => steps(page)).toEqual(["Wipe it", "Rinse the tank twice", "Refill"]);
      await press(page, "button.save");
      await expect(page).toHaveURL("/now");
      await expect(row).toContainText("Steps ticked: 0 of 3");
      await open(page, address);
      await scrollTo(page, "field.step.new");
      await expect.poll(() => steps(page)).toEqual(["Wipe it", "Rinse the tank twice", "Refill"]);
    });

    test("ticks belong to this time: Undo brings them back, and the next time starts with none", async ({ page }) => {
      const title = "Clean the bathroom";
      const task = await addTask(page.request, title, { everyDays: 1, steps: ["Sink", "Shower", "Floor"] });
      await open(page, `/tasks/${task}`);
      await scrollTo(page, "field.step.new");
      for (const place of [1, 3]) {
        const box = await at(page, place, "checkbox.step");
        await press(page, box);
        await expect(byId(page, box)).toHaveAttribute("aria-checked", "true");
      }
      const last = await at(page, 3, "checkbox.step");
      await press(page, last);
      await expect(byId(page, last)).toHaveAttribute("aria-checked", "false");
      // Nothing was saved with the form: the ticks went by themselves.
      await press(page, "link.cancel");
      const id = await occurrenceOf(page.request, title);
      const row = byId(page, `row.${id}`);
      await expect(row).toContainText("Steps ticked: 1 of 3");

      // It can be done whatever is ticked, and nothing speaks of what was left.
      await press(page, `checkbox.done.${id}`);
      await expect(byId(page, `button.undo.${id}`)).toBeVisible();
      await expect(row).not.toContainText("Steps ticked");
      await press(page, `button.undo.${id}`);
      await expect(row).toContainText("Steps ticked: 1 of 3");

      await press(page, `checkbox.done.${id}`);
      await expect(row).toHaveCount(0, { timeout: 15_000 });
      await open(page, `/tasks/${task}`);
      await scrollTo(page, "field.step.new");
      const boxes = page.locator('[flt-semantics-identifier^="checkbox.step."]');
      await expect(boxes).toHaveCount(3);
      for (const box of await boxes.all()) await expect(box).toHaveAttribute("aria-checked", "false");
    });
  });
}

test("a tick shows at once in another window", async ({ page, context }) => {
  const task = await addTask(page.request, "Pack", { steps: ["Socks", "Charger"] });
  const other = await context.newPage();
  await open(page, `/tasks/${task}`);
  await open(other, "/now");
  await scrollTo(page, "field.step.new");
  await press(page, await at(page, 2, "checkbox.step"));
  await expect(other.locator('[flt-semantics-identifier^="row."]')).toContainText("Steps ticked: 1 of 2");
});
