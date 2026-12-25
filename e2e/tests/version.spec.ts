import type { Page } from "@playwright/test";
import { byId, open, press } from "../support/app";
import { computer, expect, signedIn as test } from "../support/test";

test.use({ viewport: computer });

/**
 * Waits until the page that loads next has heard the server's version and had time to show the note. Call it before the
 * page loads. Until then the note is empty in every app, old or new.
 */
async function versionHeard(page: Page) {
  await new Promise<void>((resolve) =>
    page.on("websocket", (socket) =>
      socket.on("framereceived", ({ payload }) => {
        if (JSON.parse(payload.toString()).type === "hello") resolve();
      }),
    ),
  );
  await page.evaluate(async () => {
    for (let frame = 0; frame < 10; frame++) await new Promise(requestAnimationFrame);
  });
}

/** Loads the app under another version, as a window that was open during an upgrade has it. */
async function pretend(page: Page, other: string) {
  await page.route("**/main.dart.js*", async (route) => {
    const answer = await route.fetch();
    const script = await answer.text();
    await route.fulfill({ response: answer, body: script.replaceAll(process.env.E2E_VERSION!, other) });
  });
}

test("an app older than its server offers the new version", async ({ page }) => {
  const note = byId(page, "note.new-version");
  let heard = versionHeard(page);
  await open(page, "/now");
  await heard;
  await expect(note).toBeEmpty();

  await pretend(page, "v71.3.94");
  await page.reload();
  await expect(note).not.toBeEmpty();
  await page.unroute("**/main.dart.js*");
  heard = versionHeard(page);
  await press(page, "button.refresh");
  await heard;
  await expect(byId(page, "heading.page")).toBeVisible();
  await expect(note).toBeEmpty();
});

test("an app too old for its server shows nothing else until it is refreshed", async ({ page }) => {
  await pretend(page, "v0.0.0");
  await page.goto("/tasks?who=me");
  const refresh = byId(page, "button.too-old.refresh");
  await expect(refresh).toBeVisible();
  await expect(byId(page, "heading.page")).toBeFocused();
  await expect(byId(page, "link.nav.now")).toHaveCount(0);
  await expect(page).toHaveURL("/tasks?who=me");

  await page.unroute("**/main.dart.js*");
  await press(page, "button.too-old.refresh");
  await expect(byId(page, "link.nav.now")).toBeVisible();
  await expect(refresh).toHaveCount(0);
  await expect(page).toHaveURL("/tasks?who=me");
});
