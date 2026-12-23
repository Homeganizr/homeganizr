import type { Page } from "@playwright/test";
import { callTool, makeToken } from "./agents";
import { createPath } from "./places";
import { expect } from "./support";
import {
  addDays,
  computer,
  createTask,
  editor,
  householdToday,
  now,
  observeLive,
  openNow,
  phone,
  signedIn,
} from "./tasks";

const deep = ["Kitchen", "Cupboard", "Top shelf"];

const placeKey = (page: Page) => editor.place(page);
/** The row's chip says the place's own name, and nothing of the path above it. */
const chip = (page: Page, title: string, name: string) => now.row(page, title).getByText(name, { exact: true });
const noSideScroll = async (page: Page) =>
  expect(await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth)).toBeLessThanOrEqual(0);

for (const viewport of [phone, computer]) {
  signedIn.describe(`a task's place at ${viewport.width}px`, () => {
    signedIn.use({ viewport });

    signedIn("is chosen three levels deep by keyboard and shown on Now under the room's key", async ({ page }) => {
      await createPath(page.context().request, deep);
      await createPath(page.context().request, ["Garage"]);
      const request = page.context().request;
      const task = await createTask(request, { title: "Wipe the shelf" });
      await createTask(request, { title: "Sweep outside" });

      await page.goto(`/tasks/${task.id}`);
      await expect(placeKey(page)).toHaveText("No place");
      await placeKey(page).focus();
      await page.keyboard.press("Enter");
      const dialog = page.getByRole("dialog");
      await expect(dialog.getByRole("button", { name: "Home", exact: true })).toBeFocused();
      let level = "Home";
      for (const name of deep) {
        // The keys of a level follow its path key, so Tab reaches them without a mouse.
        const key = dialog.getByRole("listitem").getByRole("button", { name, exact: true });
        for (let presses = 0; presses < 6 && !(await key.evaluate((e) => e === document.activeElement)); presses++)
          await page.keyboard.press("Tab");
        await expect(key, `${name} is reached from ${level}`).toBeFocused();
        await page.keyboard.press("Enter");
        await expect(dialog.getByRole("button", { name, exact: true })).toBeFocused();
        level = name;
      }
      await dialog.getByRole("button", { name: "Choose this place" }).focus();
      await page.keyboard.press("Enter");
      await expect(dialog).toHaveCount(0);
      await expect(placeKey(page)).toBeFocused();
      await expect(placeKey(page)).toHaveText("Home › Kitchen › Cupboard › Top shelf");
      await noSideScroll(page);
      await editor.save(page).click();
      await expect(page).not.toHaveURL(new RegExp(task.id));

      await openNow(page);
      await expect(chip(page, "Wipe the shelf", "Top shelf")).toBeVisible();
      await expect(now.row(page, "Wipe the shelf")).not.toContainText("Cupboard");
      await editor.choose(page, "Kitchen");
      await expect(now.row(page, "Wipe the shelf")).toBeVisible();
      await expect(now.row(page, "Sweep outside")).toHaveCount(0);
      await editor.choose(page, "Garage");
      await expect(now.row(page, "Wipe the shelf")).toHaveCount(0);
      await noSideScroll(page);

      // "No place" takes it away again
      await page.goto(`/tasks/${task.id}`);
      await expect(placeKey(page)).toHaveText("Home › Kitchen › Cupboard › Top shelf");
      await editor.choosePlace(page);
      await expect(placeKey(page)).toHaveText("No place");
      await editor.save(page).click();
      await expect(page).not.toHaveURL(new RegExp(task.id));
      await openNow(page);
      await expect(now.row(page, "Wipe the shelf")).toBeVisible();
      await expect(now.row(page, "Wipe the shelf")).not.toContainText("Top shelf");
      await editor.choose(page, "Kitchen");
      await expect(now.row(page, "Wipe the shelf")).toHaveCount(0);
    });

    signedIn("shows on the Upcoming and All tasks rows, filtered by the room", async ({ page, context }) => {
      const [, , shelf] = await createPath(context.request, deep);
      await createPath(context.request, ["Garage"]);
      const day = addDays(await householdToday(context.request), 3);
      await createTask(context.request, {
        title: "Oil the hinges",
        roomId: shelf,
        when: { mode: "scheduledDay", date: day },
      });
      // on the same day with no place, so that a room's filter has something to take away
      await createTask(context.request, { title: "Water the lawn", when: { mode: "scheduledDay", date: day } });
      for (const [path, heading] of [
        ["/upcoming", "Upcoming"],
        ["/tasks", "All tasks"],
      ]) {
        await page.goto(path!);
        await expect(page.getByRole("heading", { level: 1, name: heading! })).toBeVisible();
        const row = page.getByRole("main").getByRole("listitem").filter({ hasText: "Oil the hinges" });
        await expect(row.getByText("Top shelf", { exact: true })).toBeVisible();
        await expect(row).not.toContainText("Cupboard");
        const other = page.getByRole("main").getByRole("listitem").filter({ hasText: "Water the lawn" });
        await expect(other).toBeVisible();
        await editor.choose(page, "Kitchen");
        // the other task leaving shows that the filtered list is the one drawn
        await expect(other).toHaveCount(0);
        await expect(row).toBeVisible();
        await editor.choose(page, "Garage");
        await expect(row).toHaveCount(0);
        await noSideScroll(page);
      }
    });

    signedIn(
      "falls back to No place when another client deletes the place chosen in an open editor",
      async ({ page, context }) => {
        const [, , shelf] = await createPath(context.request, deep);
        const task = await createTask(context.request, { title: "Wipe the shelf" });
        const live = observeLive(page);
        await page.goto(`/tasks/${task.id}`);
        await expect(editor.title(page)).toHaveValue("Wipe the shelf");
        await live.connected();
        await editor.choosePlace(page, ...deep);
        await expect(placeKey(page)).toHaveText("Home › Kitchen › Cupboard › Top shelf");
        await editor.title(page).fill("Typed before the delete");

        expect((await context.request.delete(`/api/v1/places/${shelf}`)).status()).toBe(204);
        await expect(placeKey(page)).toHaveText("No place");
        await expect(editor.title(page)).toHaveValue("Typed before the delete");
        await editor.save(page).click();
        await expect(page).not.toHaveURL(new RegExp(task.id));
        const saved = await (await context.request.get(`/api/v1/tasks/${task.id}`)).json();
        expect(saved.title).toBe("Typed before the delete");
        expect(saved.place_id).toBeUndefined();
      },
    );

    signedIn("set by an agent three levels deep, shows on Now", async ({ page, context, request }) => {
      const [kitchen, , shelf] = await createPath(context.request, deep);
      const token = await makeToken(context.request, { access: "read_write" });
      const made = await callTool(request, token.secret, "create_task", {
        body: { title: "Agent wipes", place_id: shelf, schedule: { kind: "oneOff", when: { mode: "noDate" } } },
      });
      expect(made.isError).toBe(false);
      expect(made.data).toMatchObject({ place_id: shelf, room_id: kitchen });
      await createTask(context.request, { title: "Sweep outside" });
      await openNow(page);
      await expect(chip(page, "Agent wipes", "Top shelf")).toBeVisible();
      await expect(now.row(page, "Sweep outside")).toBeVisible();
      await editor.choose(page, "Kitchen");
      // the task with no place leaving shows that the filtered list is the one drawn
      await expect(now.row(page, "Sweep outside")).toHaveCount(0);
      await expect(now.row(page, "Agent wipes")).toBeVisible();
    });
  });
}
