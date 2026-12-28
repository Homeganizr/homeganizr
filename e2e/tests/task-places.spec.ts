import { addPlace, addTask, removePlace } from "../support/api";
import { byId, fill, idsFrom, open, press, pressOn, scrollTo } from "../support/app";
import { expect, signedIn as test, sizes } from "../support/test";

const removeKey = "button.task-place.remove.";

for (const viewport of sizes) {
  test.describe(`at ${viewport.width}px`, () => {
    test.use({ viewport });

    test("a task is at several places: each is chosen, taken off, and leads to the task", async ({ page }) => {
      const office = await addPlace(page.request, "Office");
      const kitchen = await addPlace(page.request, "Kitchen");
      const sink = await addPlace(page.request, "Under the sink", kitchen);

      await open(page, "/tasks/new");
      await fill(page, "title", "Vacuum");
      const choose = async (...path: string[]) => {
        await scrollTo(page, "button.places.choose");
        await press(page, "button.places.choose");
        for (const id of path) await press(page, `button.picker.place.${id}`);
        await press(page, "button.picker.confirm");
        await expect(byId(page, "dialog.picker")).toHaveCount(0);
      };
      await choose(office);
      await choose(kitchen);
      await choose(kitchen, sink);
      await expect.poll(() => idsFrom(page, removeKey)).toEqual([office, kitchen, sink]);
      await press(page, `${removeKey}${kitchen}`);
      await expect.poll(() => idsFrom(page, removeKey)).toEqual([office, sink]);
      await press(page, "button.save");
      await expect(page).toHaveURL("/now");
      const row = page.locator('[flt-semantics-identifier^="row."]');
      await expect(row).toContainText("Office");
      await expect(row).toContainText("Under the sink");

      // The page of a place leads to the task, and the task comes back to it.
      await open(page, `/things/${sink}`);
      await scrollTo(page, "section.place.tasks");
      const task = byId(page, "section.place.tasks").locator('[flt-semantics-identifier^="link.task."]');
      await expect(task).toHaveText("Vacuum");
      await pressOn(task);
      await expect(page).toHaveURL(/\/tasks\/[^/]+$/);
      const address = page.url();
      await press(page, "link.cancel");
      await expect(page).toHaveURL(`/things/${sink}`);

      // A deleted place hands its task to the one that it was in.
      await removePlace(page.request, sink);
      await open(page, address);
      await scrollTo(page, `${removeKey}${kitchen}`);
      await expect.poll(() => idsFrom(page, removeKey)).toEqual([office, kitchen]);
    });

    test("the key of a room shows each task with a place in it", async ({ page }) => {
      const office = await addPlace(page.request, "Office");
      const kitchen = await addPlace(page.request, "Kitchen");
      const sink = await addPlace(page.request, "Under the sink", kitchen);
      await addTask(page.request, "Vacuum", { placeIds: [office, sink] });
      await addTask(page.request, "Sort the papers", { placeIds: [office] });
      await addTask(page.request, "Call the bank");

      await open(page, "/now");
      const titles = page.locator('[flt-semantics-identifier^="link.task."]');
      await expect(titles).toHaveCount(3);
      await press(page, `choice.room.${kitchen}`);
      await expect(titles).toHaveText(["Vacuum"]);
      await press(page, `choice.room.${office}`);
      await expect(titles).toHaveCount(2);
      await press(page, "choice.room.all");
      await expect(titles).toHaveCount(3);
    });
  });
}
