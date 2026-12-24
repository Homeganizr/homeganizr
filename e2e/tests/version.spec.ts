import { byId, open, press } from "../support/app";
import { computer, expect, signedIn as test } from "../support/test";

test.use({ viewport: computer });

test("an app older than its server offers the new version", async ({ page }) => {
  const version = process.env.E2E_VERSION!;
  await open(page, "/now");
  await expect(byId(page, "note.new-version")).toBeEmpty();

  // The same app under another version, as a window that was open during an upgrade has it.
  await page.route("**/main.dart.js*", async (route) => {
    const answer = await route.fetch();
    const script = await answer.text();
    await route.fulfill({ response: answer, body: script.replaceAll(version, "v71.3.94") });
  });
  await page.reload();
  const note = byId(page, "note.new-version");
  await expect(note).not.toBeEmpty();
  await page.unroute("**/main.dart.js*");
  await press(page, "button.refresh");
  await expect(byId(page, "heading.page")).toBeVisible();
  await expect(note).toBeEmpty();
});
