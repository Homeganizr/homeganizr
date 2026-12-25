import { addItem, addPlace } from "../support/api";
import { byId, fill, open, press, pressOn, scrollTo } from "../support/app";
import { expect, signedIn as test, sizes } from "../support/test";

for (const viewport of sizes) {
  test.describe(`at ${viewport.width}px`, () => {
    test.use({ viewport });

    test("a task names an item, each leads to the other, and a deleted item leaves the task", async ({ page }) => {
      const garage = await addPlace(page.request, "Garage");
      const filter = await addItem(page.request, garage, "AC filters", { quantity: 1, minimum: 2 });

      await open(page, "/tasks/new");
      await fill(page, "title", "Change the AC filters");
      await scrollTo(page, "button.items.choose");
      await press(page, "button.items.choose");
      await press(page, `button.picker.place.${garage}`);
      await press(page, `button.picker.item.${filter}`);
      await expect(byId(page, "dialog.picker")).toHaveCount(0);
      const row = byId(page, `row.item.${filter}`);
      await expect(row).toContainText("Garage");
      await expect(row).toContainText("1 left, keep at least 2");
      await press(page, "button.save");
      await expect(page).toHaveURL("/now");

      // From the task to the item.
      const onNow = page.locator('[flt-semantics-identifier^="link.task."]');
      await expect(onNow).toHaveText("Change the AC filters");
      await pressOn(onNow);
      await scrollTo(page, `link.item.${filter}`);
      await expect(row).toContainText("1 left, keep at least 2");
      await press(page, `link.item.${filter}`);
      await expect(page).toHaveURL(`/things/items/${filter}`);

      // From the item to the task, and back.
      await scrollTo(page, "section.item.tasks");
      const task = byId(page, "section.item.tasks").locator('[flt-semantics-identifier^="link.task."]');
      await expect(task).toHaveText("Change the AC filters");
      await pressOn(task);
      await expect(page).toHaveURL(/\/tasks\/[^/]+$/);
      const address = page.url();
      await press(page, "link.cancel");
      await expect(page).toHaveURL(`/things/items/${filter}`);

      await scrollTo(page, "button.item.delete");
      await press(page, "button.item.delete");
      await press(page, "button.item.delete.confirm");
      await expect(page).not.toHaveURL(`/things/items/${filter}`);
      await open(page, address);
      await scrollTo(page, "button.items.choose");
      await expect(byId(page, "button.items.choose")).toBeVisible();
      await expect(row).toHaveCount(0);
    });
  });
}
