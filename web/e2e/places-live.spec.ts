import type { Browser, Page } from "@playwright/test";
import { expect, newBrowserContext, open, type Member } from "./support";
import {
  computer,
  createRoom,
  createTask,
  editor,
  inScratchDatabase,
  listPlaces,
  observeLive,
  phone,
  signedIn,
  signInAs,
} from "./tasks";

/** The tree as the Things screen nests it: every place as its path, top to bottom. */
const tree = (page: Page) =>
  page.locator("main [data-place-id]").evaluateAll((rows) =>
    rows.map((row) => {
      const path: string[] = [];
      for (let item = row.closest("li"); item; item = item.parentElement?.closest("li") ?? null)
        path.unshift(item.querySelector(":scope > [data-place-id] a")?.textContent ?? "");
      return path.join("/");
    }),
  );
const shows = (page: Page, paths: string[]) => expect.poll(() => tree(page)).toEqual(paths);

const heading = (page: Page, name: string) => page.getByRole("heading", { level: 1, name, exact: true });
const handle = (page: Page, name: string) => page.getByRole("button", { name: `Move ${name}`, exact: true });

/** Adds through the field of the page shown: a room on Things, a place inside on a place's page. */
async function add(page: Page, label: "Add a room" | "Add a place inside", name: string) {
  await page.getByLabel(label).fill(name);
  await page.getByRole("button", { name: "Add", exact: true }).click();
  await expect(handle(page, name)).toBeVisible();
}

async function goInto(page: Page, name: string) {
  await page.getByRole("main").getByRole("link", { name, exact: true }).click();
  await expect(heading(page, name)).toBeVisible();
}

/** Picks a destination in the open picker, from Home down, and confirms. */
async function moveTo(page: Page, ...path: string[]) {
  await page.getByRole("button", { name: "Move", exact: true }).click();
  const dialog = page.getByRole("dialog");
  await dialog.getByRole("navigation", { name: "Path" }).getByRole("button", { name: "Home", exact: true }).click();
  for (const name of path) await dialog.getByRole("button", { name, exact: true }).click();
  await dialog.getByRole("button", { name: "Move here" }).click();
  await expect(dialog).toHaveCount(0);
}

/** A second window of the same member: its own session and socket, already listening. */
async function secondWindow(browser: Browser, baseURL: string | undefined, member: Member, viewport: typeof phone) {
  const context = await newBrowserContext(browser, { viewport, baseURL });
  const page = await context.newPage();
  const live = observeLive(page);
  await signInAs(page, member);
  await open(page, "/things", "Things");
  await live.connected();
  return { context, page };
}

/**
 * The place a task is stored at. The API only says which room it is in, so the deeper place is read from this run's own
 * scratch database.
 */
const placeOf = (taskId: string) =>
  inScratchDatabase(
    () => `\\pset tuples_only on\n\\pset format unaligned\nSELECT place_id FROM tasks WHERE id = '${taskId}';\n`,
  )
    .trim()
    .split("\n")
    .at(-1);

for (const viewport of [phone, computer]) {
  signedIn.describe(`places followed live at ${viewport.width}px`, () => {
    signedIn.use({ viewport });

    signedIn(
      "a second window follows an add two levels deep, a rename, a reorder, a move and a delete",
      async ({ page, browser, member, baseURL }) => {
        const other = await secondWindow(browser, baseURL, member, viewport);
        const onPage = await other.context.newPage();
        try {
          await open(page, "/things", "Things");

          await add(page, "Add a room", "Garage");
          await add(page, "Add a room", "Cellar");
          await shows(other.page, ["Home", "Home/Garage", "Home/Cellar"]);

          await goInto(page, "Garage");
          await add(page, "Add a place inside", "Cupboard");
          await goInto(page, "Cupboard");
          await add(page, "Add a place inside", "Shelf");
          await add(page, "Add a place inside", "Box");
          await shows(other.page, [
            "Home",
            "Home/Garage",
            "Home/Garage/Cupboard",
            "Home/Garage/Cupboard/Shelf",
            "Home/Garage/Cupboard/Box",
            "Home/Cellar",
          ]);

          // A window that stays on the page of the place that changes.
          const onPageLive = observeLive(onPage);
          await onPage.goto(page.url());
          await expect(heading(onPage, "Cupboard")).toBeVisible();
          await onPageLive.connected();

          await page.getByRole("button", { name: "Rename", exact: true }).focus();
          await page.keyboard.press("Enter");
          await expect(page.getByLabel("Name")).toBeFocused();
          await page.keyboard.type("Big cupboard");
          await page.keyboard.press("Enter");
          await expect(heading(page, "Big cupboard")).toBeVisible();
          await expect(heading(onPage, "Big cupboard")).toBeVisible();
          await shows(other.page, [
            "Home",
            "Home/Garage",
            "Home/Garage/Big cupboard",
            "Home/Garage/Big cupboard/Shelf",
            "Home/Garage/Big cupboard/Box",
            "Home/Cellar",
          ]);

          await handle(page, "Box").focus();
          await page.keyboard.press("ArrowUp");
          await expect(handle(page, "Box")).toBeFocused();
          await shows(other.page, [
            "Home",
            "Home/Garage",
            "Home/Garage/Big cupboard",
            "Home/Garage/Big cupboard/Box",
            "Home/Garage/Big cupboard/Shelf",
            "Home/Cellar",
          ]);

          await moveTo(page, "Cellar");
          const moved = [
            "Home",
            "Home/Garage",
            "Home/Cellar",
            "Home/Cellar/Big cupboard",
            "Home/Cellar/Big cupboard/Box",
            "Home/Cellar/Big cupboard/Shelf",
          ];
          await shows(other.page, moved);
          await expect(onPage.getByRole("navigation", { name: "Path" })).toContainText("Cellar");

          await page.getByRole("button", { name: "Delete place" }).click();
          const dialog = page.getByRole("dialog");
          await expect(dialog).toContainText("The places inside it, its things and its tasks move up to Cellar.");
          await dialog.getByRole("button", { name: "Delete place" }).click();
          await expect(heading(page, "Cellar")).toBeVisible();
          const left = ["Home", "Home/Garage", "Home/Cellar", "Home/Cellar/Box", "Home/Cellar/Shelf"];
          await shows(other.page, left);
          await expect(onPage.getByText("This place isn't here any more.")).toBeVisible();

          await other.page.reload();
          await shows(other.page, left);
        } finally {
          await other.context.close();
        }
      },
    );

    signedIn(
      "a task keeps its deep place when the member saves it without touching Room",
      async ({ page, context }) => {
        const study = await createRoom(context.request, "Study");
        await createRoom(context.request, "Garage");
        const task = await createTask(context.request, { title: "Dust the desk", roomId: study.id });

        // The room becomes a deeper place through the picker: its task now sits two levels down.
        await open(page, `/things/${study.id}`, "Study");
        await moveTo(page, "Garage");

        await page.goto(`/tasks/${task.id}`);
        await expect(editor.title(page)).toHaveValue("Dust the desk");
        await expect(editor.room(page).locator("option:checked")).toHaveText("Garage");
        await expect(editor.room(page).locator("option")).toHaveText(["No room", "Garage"]);
        await editor.title(page).fill("Dust the whole desk");
        await editor.save(page).click();
        await expect(page).not.toHaveURL(new RegExp(task.id));
        expect(placeOf(task.id)).toBe(study.id);

        // Touching Room is still obeyed.
        await page.goto(`/tasks/${task.id}`);
        await expect(editor.title(page)).toHaveValue("Dust the whole desk");
        await editor.room(page).selectOption({ label: "No room" });
        await editor.save(page).click();
        await expect(page).not.toHaveURL(new RegExp(task.id));
        expect(placeOf(task.id)).toBe("");
        expect((await listPlaces(context.request)).map((place) => place.name)).toEqual(["Home", "Garage", "Study"]);
      },
    );

    signedIn(
      "an editor left open while its room is moved deeper saves without losing the place",
      async ({ page, context }) => {
        const study = await createRoom(context.request, "Study");
        const garage = await createRoom(context.request, "Garage");
        const task = await createTask(context.request, { title: "Dust the desk", roomId: study.id });
        const live = observeLive(page);
        await page.goto(`/tasks/${task.id}`);
        await expect(editor.title(page)).toHaveValue("Dust the desk");
        await editor.title(page).fill("Typed before the move");
        await live.connected();

        const moved = await context.request.put(`/api/v1/places/${study.id}/parent`, {
          data: { parent_id: garage.id },
        });
        expect(moved.status(), await moved.text()).toBe(200);
        await expect(editor.room(page).locator("option")).toHaveText(["No room", "Garage"]);
        await expect(editor.title(page)).toHaveValue("Typed before the move");
        await editor.save(page).click();
        await expect(page).not.toHaveURL(new RegExp(task.id));
        const saved = await (await context.request.get(`/api/v1/tasks/${task.id}`)).json();
        expect(saved).toMatchObject({ title: "Typed before the move", room_id: garage.id });
        expect(placeOf(task.id)).toBe(study.id);
      },
    );
  });
}
