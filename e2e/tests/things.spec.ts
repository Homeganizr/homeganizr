import { addItem, addPlace, day, places } from "../support/api";
import { byId, fill, idsFrom, open, press, pressOn, scrollTo } from "../support/app";
import { computer, expect, signedIn as test, sizes } from "../support/test";

for (const viewport of sizes) {
  test.describe(`at ${viewport.width}px`, () => {
    test.use({ viewport });

    test("the tree opens folded, and a room opens", async ({ page }) => {
      const garage = await addPlace(page.request, "Garage");
      const shelf = await addPlace(page.request, "Shelf", garage);
      await open(page, "/things");
      await expect(byId(page, `row.place.${garage}`)).toBeVisible();
      await expect(byId(page, `button.fold.${garage}`)).toHaveAttribute("aria-expanded", "false");
      await expect(byId(page, `row.place.${shelf}`)).toHaveCount(0);
      await press(page, `button.fold.${garage}`);
      await expect(byId(page, `button.fold.${garage}`)).toHaveAttribute("aria-expanded", "true");
      await expect(byId(page, `row.place.${shelf}`)).toBeVisible();
    });

    test("a place is added, renamed, moved and deleted", async ({ page }) => {
      const garage = await addPlace(page.request, "Garage");
      await open(page, "/things");
      await expect(byId(page, `row.place.${garage}`)).toBeVisible();
      await fill(page, "place.new", "Kichen");
      await press(page, "button.place.add");
      await pressOn(page.locator('[flt-semantics-identifier^="link.place."]').filter({ hasText: "Kichen" }));
      await expect(byId(page, "heading.page")).toHaveText("Kichen");

      await press(page, "button.rename");
      await fill(page, "place.name", "Kitchen");
      await press(page, "button.place.save");
      await expect(byId(page, "heading.page")).toHaveText("Kitchen");

      await press(page, "button.move");
      await press(page, `button.picker.place.${garage}`);
      await press(page, "button.picker.confirm");
      await expect(byId(page, "dialog.picker")).toHaveCount(0);
      await expect(byId(page, `link.path.${garage}`)).toBeVisible();
      const kitchen = (await places(page.request)).find(({ name }) => name === "Kitchen")!;
      expect(kitchen.parent_id).toBe(garage);

      await press(page, "button.delete");
      await press(page, "button.delete.confirm");
      await expect(page).toHaveURL(`/things/${garage}`);
      expect((await places(page.request)).map(({ name }) => name)).not.toContain("Kitchen");
    });

    test("an item is added, counted, moved and found", async ({ page }) => {
      const garage = await addPlace(page.request, "Garage");
      const cellar = await addPlace(page.request, "Cellar");
      await open(page, `/things/${garage}`);
      await scrollTo(page, "link.items.add");
      await press(page, "link.items.add");
      await fill(page, "item.name", "Light bulbs");
      await fill(page, "item.quantity", "4");
      await press(page, "button.item.save");
      await expect(page).toHaveURL(new RegExp(`/things/${garage}(\\?|$)`));

      await expect.poll(() => idsFrom(page, "quantity.")).toHaveLength(1);
      const [item] = await idsFrom(page, "quantity.");
      await press(page, `button.more.${item}`);
      await press(page, `button.more.${item}`);
      await press(page, `button.fewer.${item}`);
      await expect(byId(page, `quantity.${item}`)).toContainText("5");
      await expect.poll(async () => (await (await page.request.get(`/api/v1/items/${item}`)).json()).quantity).toBe(5);

      await press(page, `link.${item}`);
      await press(page, "button.item.place");
      await press(page, "button.picker.path." + (await places(page.request)).find((place) => !place.parent_id)!.id);
      await press(page, `button.picker.place.${cellar}`);
      await press(page, "button.picker.confirm");
      await expect(byId(page, "dialog.picker")).toHaveCount(0);

      await open(page, "/things");
      await fill(page, "find", "ligt bulb");
      await expect(byId(page, `row.found.${item}`)).toContainText("Cellar");
      await press(page, `link.found.${item}`);
      await expect(page).toHaveURL(`/things/${cellar}?mark=${item}`);
      await expect(byId(page, `row.${item}`)).toBeVisible();
    });
  });
}

test.describe("on a computer", () => {
  test.use({ viewport: computer });

  test("places change their order with the arrow keys on the handle", async ({ page }) => {
    const hall = await addPlace(page.request, "Hall");
    const attic = await addPlace(page.request, "Attic");
    const cellar = await addPlace(page.request, "Cellar");
    await open(page, "/things");
    await expect.poll(() => idsFrom(page, "handle.")).toEqual([hall, attic, cellar]);
    const saved = () =>
      page.waitForResponse((answer) => answer.url().endsWith("/order") && answer.request().method() === "PUT");
    let answer = saved();
    await byId(page, `handle.${cellar}`).focus();
    await page.keyboard.press("ArrowUp");
    await expect.poll(() => idsFrom(page, "handle.")).toEqual([hall, cellar, attic]);
    expect((await answer).ok()).toBe(true);
    // The focus stays on the row that moved.
    answer = saved();
    await page.keyboard.press("ArrowUp");
    await expect.poll(() => idsFrom(page, "handle.")).toEqual([cellar, hall, attic]);
    expect((await answer).ok()).toBe(true);
    await page.reload();
    await expect.poll(() => idsFrom(page, "handle.")).toEqual([cellar, hall, attic]);
  });

  test("the lists show what expires soon and what runs low", async ({ page }) => {
    const pantry = await addPlace(page.request, "Pantry");
    const milk = await addItem(page.request, pantry, "Milk", { expires_on: day(3) });
    const rice = await addItem(page.request, pantry, "Rice", { quantity: 1, minimum: 2 });
    await addItem(page.request, pantry, "Salt", { quantity: 9, minimum: 1, expires_on: day(900) });
    await open(page, "/things");
    await press(page, "link.lists.expiring");
    await expect(page).toHaveURL("/things/lists");
    await expect(byId(page, `row.${milk}`)).toContainText("Pantry");
    expect(await idsFrom(page, "row.")).toEqual([milk]);
    await press(page, "link.lists.low");
    await expect(byId(page, `row.${rice}`)).toBeVisible();
    expect(await idsFrom(page, "row.")).toEqual([rice]);
    await press(page, `button.more.${rice}`);
    await expect.poll(async () => (await (await page.request.get(`/api/v1/items/${rice}`)).json()).quantity).toBe(2);
  });

  test("a picture is added to a place, and removed", async ({ page }) => {
    const shed = await addPlace(page.request, "Shed");
    await open(page, `/things/${shed}`);
    await scrollTo(page, "button.picture.file");
    const chooser = page.waitForEvent("filechooser");
    await press(page, "button.picture.file");
    await (await chooser).setFiles({ name: "shed.png", mimeType: "image/png", buffer: await page.screenshot() });
    await expect(byId(page, "image.picture")).toBeVisible();
    await page.reload();
    await scrollTo(page, "image.picture");
    await expect(byId(page, "image.picture")).toBeVisible();

    await scrollTo(page, "button.picture.remove");
    await press(page, "button.picture.remove");
    await press(page, "button.picture.remove.confirm");
    await expect(byId(page, "dialog.picture.remove")).toHaveCount(0);
    await expect(byId(page, "button.picture.file")).toBeVisible();
    await expect(byId(page, "image.picture")).toHaveCount(0);
    expect((await places(page.request)).find(({ id }) => id === shed)).not.toHaveProperty("picture");
  });
});
