import { addTask, joinHousehold, occurrenceOf } from "../support/api";
import { byId, fill, open, press } from "../support/app";
import { expect, signedIn as test, sizes } from "../support/test";

for (const viewport of sizes) {
  test.describe(`at ${viewport.width}px`, () => {
    test.use({ viewport });

    test("a task with a schedule is added", async ({ page }) => {
      await open(page, "/tasks/new");
      await fill(page, "title", "Clean the filter");
      await press(page, "choice.kind.afterCompletion");
      await fill(page, "every", "3");
      await press(page, "select.unit");
      await press(page, "select.unit.weeks");
      await expect(byId(page, "select.unit")).toContainText("weeks");
      await press(page, "button.save");
      await expect(page).not.toHaveURL("/tasks/new");

      await open(page, "/tasks");
      const row = byId(page, "section.running").locator('[flt-semantics-identifier^="row."]');
      await expect(row).toHaveCount(1);
      await expect(row).toContainText("Clean the filter");
      await expect(row).toContainText(/every 3 weeks/i);
      await open(page, "/now");
      await expect(page.locator('[flt-semantics-identifier^="link.task."]')).toHaveText("Clean the filter");
    });

    test('"Add task" in the head of the page opens the editor, which returns there', async ({ page }) => {
      await open(page, "/upcoming");
      await press(page, "link.add-task");
      await expect(page).toHaveURL("/tasks/new");
      await fill(page, "title", "Sweep the porch");
      await press(page, "button.save");
      await expect(page).toHaveURL("/upcoming");
    });

    test("a task is done, and undone", async ({ page }) => {
      await addTask(page.request, "Water the plants");
      const row = await occurrenceOf(page.request, "Water the plants");
      await open(page, "/now");
      await press(page, `checkbox.done.${row}`);
      await press(page, `button.undo.${row}`);
      await expect(byId(page, `button.undo.${row}`)).toHaveCount(0);
      await expect(byId(page, `checkbox.done.${row}`)).toHaveAttribute("aria-checked", "false");
      await expect.poll(() => occurrenceOf(page.request, "Water the plants")).toBe(row);

      await press(page, `checkbox.done.${row}`);
      await expect(byId(page, `button.undo.${row}`)).toBeVisible();
      // It leaves by itself when the time to undo is over.
      await expect(byId(page, `row.${row}`)).toHaveCount(0);
      await page.reload();
      await expect(byId(page, "heading.page")).toBeVisible();
      await expect(byId(page, `row.${row}`)).toHaveCount(0);
    });
  });
}

test("a task is paused and resumed", async ({ page }) => {
  const task = await addTask(page.request, "Descale the kettle", { everyDays: 30 });
  const row = await occurrenceOf(page.request, "Descale the kettle");
  const pause = byId(page, "toggle.paused");
  const answered = (write: string) => page.waitForResponse((answer) => answer.url().endsWith(`/${task}/${write}`));
  await open(page, `/tasks/${task}`);
  await Promise.all([answered("pause"), press(page, "toggle.paused")]);
  await expect(pause).toHaveAttribute("aria-checked", "true");
  await open(page, "/tasks");
  await expect(byId(page, "section.paused")).toContainText("Descale the kettle");
  await open(page, "/now");
  await expect(byId(page, `row.${row}`)).toHaveCount(0);

  await open(page, `/tasks/${task}`);
  await Promise.all([answered("resume"), press(page, "toggle.paused")]);
  await expect(pause).toHaveAttribute("aria-checked", "false");
  await open(page, "/now");
  await expect(page.locator('[flt-semantics-identifier^="link.task."]')).toHaveText("Descale the kettle");
});

test("what one member does shows at once in the window of another", async ({ page, otherBrowser }) => {
  const theirs = await otherBrowser();
  await joinHousehold(page.request, theirs.context().request, "Robin");
  await open(page, "/now");
  await open(theirs, "/now");

  await addTask(page.request, "Take out the bins");
  const row = await occurrenceOf(page.request, "Take out the bins");
  await expect(byId(page, `row.${row}`)).toBeVisible();
  await expect(byId(theirs, `row.${row}`)).toBeVisible();
  await press(theirs, `checkbox.done.${row}`);
  await expect(byId(page, `row.${row}`)).toHaveCount(0);
});
