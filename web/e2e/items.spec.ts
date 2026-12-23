import type { APIRequestContext, Browser, Page } from "@playwright/test";
import { expect, newBrowserContext, open, type Member, POLL_REQUEST_TIMEOUT, unlessTimedOut } from "./support";
import { createPath } from "./places";
import { computer, createRoom, listPlaces, observeLive, phone, signedIn, signInAs } from "./tasks";

const heading = (page: Page, name: string) => page.getByRole("heading", { level: 1, name, exact: true });
/** A row of a list of items, by the link that carries the item's name. */
const row = (page: Page, name: string) =>
  page.locator("main li").filter({ has: page.getByRole("link", { name, exact: true }) });
const count = (page: Page, name: string) => row(page, name).getByRole("group", { name: `Quantity of ${name}` });
const plus = (page: Page, name: string) => page.getByRole("button", { name: `One more ${name}`, exact: true });
const minus = (page: Page, name: string) => page.getByRole("button", { name: `One fewer ${name}`, exact: true });
const find = (page: Page) => page.getByRole("searchbox", { name: "Find a thing or a place" });
const save = (page: Page) => page.getByRole("button", { name: "Save", exact: true });

async function createItem(
  request: APIRequestContext,
  placeId: string,
  item: { name: string; quantity?: number; minimum?: number; expires_on?: string },
) {
  const response = await request.post("/api/v1/items", { data: { place_id: placeId, ...item } });
  expect(response.status(), await response.text()).toBe(201);
  return (await response.json()) as { id: string };
}

async function readItem(request: APIRequestContext, id: string, options?: { timeout: number }) {
  const response = await request.get(`/api/v1/items/${id}`, options);
  expect(response.status(), await response.text()).toBe(200);
  return (await response.json()) as { name: string; place_id: string; quantity?: number; minimum?: number };
}

const polledItem = (request: APIRequestContext, id: string) =>
  unlessTimedOut(readItem(request, id, { timeout: POLL_REQUEST_TIMEOUT }));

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

for (const viewport of [phone, computer]) {
  signedIn.describe(`items at ${viewport.width}px`, () => {
    signedIn.use({ viewport });

    signedIn("adds an item in a place, edits it and deletes it after a question", async ({ page, context }) => {
      const [garage] = await createPath(context.request, ["Garage"]);
      await open(page, `/things/${garage}`, "Garage");
      await expect(page.getByText("Nothing here yet")).toBeVisible();

      await page.getByRole("link", { name: "Add item" }).click();
      await expect(heading(page, "New item")).toBeVisible();
      await save(page).click();
      await expect(page.getByText("An item needs a name")).toBeVisible();
      await page.getByLabel("Name").fill("Drill");
      await page.getByLabel("Quantity", { exact: true }).fill("2");
      await page.getByLabel("Keep at least").fill("1");
      await save(page).dblclick();
      await expect(heading(page, "Garage")).toBeVisible();
      await expect(row(page, "Drill")).toContainText("Keep at least 1");
      await expect(count(page, "Drill")).toContainText("2");
      await expect(page.locator("main li").getByRole("link", { name: "Drill" })).toHaveCount(1);

      await row(page, "Drill").getByRole("link", { name: "Drill" }).click();
      await expect(heading(page, "Edit item")).toBeVisible();
      await page.getByLabel("Name").fill("Cordless drill");
      await page.getByLabel("Keep at least").fill("");
      await save(page).click();
      await expect(row(page, "Cordless drill")).toBeVisible();
      await expect(row(page, "Cordless drill")).not.toContainText("Keep at least");

      await row(page, "Cordless drill").getByRole("link", { name: "Cordless drill" }).click();
      await page.getByRole("button", { name: "Delete item" }).click();
      const dialog = page.getByRole("dialog");
      await expect(dialog).toContainText("Delete Cordless drill?");
      await expect(dialog.getByRole("button", { name: "Keep it" })).toBeFocused();
      await page.keyboard.press("Escape");
      await expect(dialog).toHaveCount(0);
      await page.getByRole("button", { name: "Delete item" }).click();
      await dialog.getByRole("button", { name: "Delete item" }).click();
      await expect(heading(page, "Garage")).toBeVisible();
      await expect(page.getByText("Nothing here yet")).toBeVisible();
    });

    signedIn("counts with the keys and adds up a run of presses", async ({ page, context }) => {
      const [garage] = await createPath(context.request, ["Garage"]);
      const item = await createItem(context.request, garage!, { name: "Batteries", quantity: 1 });
      const sent: string[] = [];
      page.on("request", (request) => {
        if (request.url().includes("/quantity-changes")) sent.push(request.postData() ?? "");
      });
      await open(page, `/things/${garage}`, "Garage");

      for (let press = 0; press < 5; press++) await plus(page, "Batteries").click();
      await expect(count(page, "Batteries")).toContainText("6");
      await expect.poll(async () => (await polledItem(context.request, item.id))?.quantity).toBe(6);
      expect(sent).toHaveLength(1);

      for (let press = 0; press < 6; press++) await minus(page, "Batteries").click();
      await expect(count(page, "Batteries")).toContainText("0");
      await expect(minus(page, "Batteries")).toHaveAttribute("aria-disabled", "true");
      await expect.poll(async () => (await polledItem(context.request, item.id))?.quantity).toBe(0);
      await page.reload();
      await expect(count(page, "Batteries")).toContainText("0");
    });

    signedIn("counts both of two windows pressing at once", async ({ page, context, browser, member, baseURL }) => {
      const [garage] = await createPath(context.request, ["Garage"]);
      const item = await createItem(context.request, garage!, { name: "Nails", quantity: 10 });
      const other = await secondWindow(browser, baseURL, member, viewport);
      try {
        // Both windows listen before either presses: a change made before a window's socket has greeted is not sent to it.
        const live = observeLive(page);
        await open(page, `/things/${garage}`, "Garage");
        await live.connected();
        const otherLive = observeLive(other.page);
        await other.page.goto(`/things/${garage}`);
        await expect(plus(other.page, "Nails")).toBeVisible();
        await otherLive.connected();
        await Promise.all([plus(page, "Nails").click(), plus(other.page, "Nails").click()]);
        await expect.poll(async () => (await polledItem(context.request, item.id))?.quantity).toBe(12);
        await expect(count(page, "Nails")).toContainText("12");
        await expect(count(other.page, "Nails")).toContainText("12");
      } finally {
        await other.context.close();
      }
    });

    signedIn("moves an item to another place with the picker", async ({ page, context }) => {
      const [, shelf] = await createPath(context.request, ["Garage", "Top shelf"]);
      const kitchen = await createRoom(context.request, "Kitchen");
      const item = await createItem(context.request, shelf!, { name: "Flour", quantity: 3 });
      await open(page, `/things/${shelf}`, "Top shelf");
      await row(page, "Flour").getByRole("link", { name: "Flour" }).click();

      await page.getByRole("button", { name: "Move to another place" }).click();
      const dialog = page.getByRole("dialog");
      await dialog.getByRole("navigation", { name: "Path" }).getByRole("button", { name: "Home" }).click();
      await dialog.getByRole("button", { name: "Kitchen", exact: true }).click();
      await dialog.getByRole("button", { name: "Move here" }).click();
      await expect(dialog).toHaveCount(0);
      await expect.poll(async () => (await polledItem(context.request, item.id))?.place_id).toBe(kitchen.id);

      await page.goto(`/things/${kitchen.id}`);
      await expect(count(page, "Flour")).toContainText("3");
      await page.goto(`/things/${shelf}`);
      await expect(page.getByText("Nothing here yet")).toBeVisible();
    });

    signedIn("finds a misspelt and unaccented name and opens the result", async ({ page, context }) => {
      const [, stable] = await createPath(context.request, ["Barn", "Écurie"]);
      const item = await createItem(context.request, stable!, { name: "Étrille" });
      await createItem(context.request, stable!, { name: "Bucket" });
      await open(page, "/things", "Things");

      await find(page).fill("ecurie");
      await expect(page.getByRole("link", { name: "Écurie", exact: true })).toBeVisible();
      await find(page).fill("etrile");
      await expect(row(page, "Étrille")).toContainText("Home › Barn › Écurie");
      await expect(page.getByRole("link", { name: "Bucket" })).toHaveCount(0);
      await page.getByRole("link", { name: "Étrille", exact: true }).click();
      await expect(heading(page, "Écurie")).toBeVisible();
      await expect(page).toHaveURL(new RegExp(`mark=${item.id}`));
      await expect(page.getByRole("link", { name: "Étrille", exact: true })).toBeFocused();

      await page.goBack();
      await expect(find(page)).toHaveValue("etrile");
      await find(page).fill("zzzzzz");
      await expect(page.getByText("Nothing by that name")).toBeVisible();
      await find(page).press("Escape");
      await expect(find(page)).toHaveValue("");
    });

    signedIn(
      "a second window follows an add, a count, a rename, a move and a delete",
      async ({ page, context, browser, member, baseURL }) => {
        const garage = await createRoom(context.request, "Garage");
        const kitchen = await createRoom(context.request, "Kitchen");
        const other = await secondWindow(browser, baseURL, member, viewport);
        try {
          const inGarage = observeLive(other.page);
          await other.page.goto(`/things/${garage.id}`);
          await expect(other.page.getByText("Nothing here yet")).toBeVisible();
          await inGarage.connected();

          const item = await createItem(context.request, garage.id, { name: "Glue", quantity: 1 });
          await expect(count(other.page, "Glue")).toContainText("1");

          await open(page, `/things/${garage.id}`, "Garage");
          await plus(page, "Glue").click();
          await expect(count(other.page, "Glue")).toContainText("2");

          await page.goto(`/things/items/${item.id}`);
          await page.getByLabel("Name").fill("Wood glue");
          await save(page).click();
          await expect(row(other.page, "Wood glue")).toBeVisible();

          await page.goto(`/things/items/${item.id}`);
          await page.getByRole("button", { name: "Move to another place" }).click();
          const dialog = page.getByRole("dialog");
          await dialog.getByRole("navigation", { name: "Path" }).getByRole("button", { name: "Home" }).click();
          await dialog.getByRole("button", { name: "Kitchen", exact: true }).click();
          await dialog.getByRole("button", { name: "Move here" }).click();
          await expect(other.page.getByText("Nothing here yet")).toBeVisible();
          const inKitchen = observeLive(other.page);
          await other.page.goto(`/things/${kitchen.id}`);
          await expect(row(other.page, "Wood glue")).toBeVisible();
          await inKitchen.connected();

          await page.getByRole("button", { name: "Delete item" }).click();
          await dialog.getByRole("button", { name: "Delete item" }).click();
          await expect(other.page.getByText("Nothing here yet")).toBeVisible();
        } finally {
          await other.context.close();
        }
      },
    );

    signedIn("moves a place's things up one level when the place is deleted", async ({ page, context }) => {
      const [garage, cupboard] = await createPath(context.request, ["Garage", "Cupboard"]);
      const item = await createItem(context.request, cupboard!, { name: "Tape", quantity: 4 });
      await open(page, `/things/${cupboard}`, "Cupboard");
      await page.getByRole("button", { name: "Delete place" }).click();
      const dialog = page.getByRole("dialog");
      await expect(dialog).toContainText("Its things and its tasks move up to Garage.");
      await dialog.getByRole("button", { name: "Delete place" }).click();
      await expect(heading(page, "Garage")).toBeVisible();
      await expect(count(page, "Tape")).toContainText("4");
      expect((await readItem(context.request, item.id)).place_id).toBe(garage);
      expect((await listPlaces(context.request)).map((place) => place.name)).toEqual(["Home", "Garage"]);
    });
  });
}
