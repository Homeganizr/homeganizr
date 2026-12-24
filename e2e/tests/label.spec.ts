import { readFile } from "node:fs/promises";
import { addPlace } from "../support/api";
import { byId, open, press } from "../support/app";
import { readLabel } from "../support/label";
import { expect, signedIn as test, sizes } from "../support/test";

for (const viewport of sizes) {
  test.describe(`at ${viewport.width}px`, () => {
    test.use({ viewport });

    test("the label of a place is a PDF whose code opens the place", async ({ page, baseURL }) => {
      const kitchen = await addPlace(page.request, "Kitchen");
      const shelf = await addPlace(page.request, "Top shelf", kitchen);
      await open(page, `/things/${shelf}`);
      await press(page, "link.label");
      await expect(page).toHaveURL(`/things/${shelf}/label`);
      await expect(byId(page, "image.code")).toBeVisible();
      const download = page.waitForEvent("download");
      await press(page, "button.label.download");
      const file = await download;
      expect(file.suggestedFilename()).toMatch(/\.pdf$/);
      const label = await readLabel(new Uint8Array(await readFile(await file.path())));
      expect(label.pages).toBe(1);
      expect(label.words).toContain("Top shelf");
      expect(label.code).toBe(`${baseURL}/things/${shelf}`);
    });
  });
}
