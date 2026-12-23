/**
 * A screen reads its data before its live connection has said `hello`. What another client changes in between is never
 * announced to it, so the first `hello` reads the screen again: the change shows without a reload, what was typed in a
 * form stays, and nothing shows that the screen would not show otherwise.
 */
import type { APIRequestContext, Page, WebSocketRoute } from "@playwright/test";
import { createMember, expect, newBrowserContext, open } from "./support";
import { createPath } from "./places";
import { calmTimeZone, computer, createRoom, createTask, now, phone, signedIn } from "./tasks";

/** Words that would say a day was missed or a task dropped. */
const blame = /missed|\blate\b|overdue|expired|superseded|replaced|dropped|discarded|streak/i;

/**
 * Keeps the live connection from the server until `release`, so that no `hello` arrives. The app gives a connection up
 * after 10 seconds and the next one would read the screen again whatever the first `hello` does, so `release` also
 * checks that the gap was shorter than that.
 */
async function holdLive(page: Page) {
  let held: WebSocketRoute | undefined;
  let since = 0;
  let released = false;
  let greetings = 0;
  const connect = (client: WebSocketRoute) => {
    const server = client.connectToServer();
    server.onMessage((frame) => {
      if ((JSON.parse(frame.toString()) as { type: string }).type === "hello") greetings += 1;
      client.send(frame);
    });
  };
  await page.routeWebSocket("**/api/v1/live", (client) => {
    since ||= Date.now();
    if (released) connect(client);
    else held = client;
  });
  return {
    release: async () => {
      await expect.poll(() => held !== undefined).toBe(true);
      expect(greetings, "no hello before the change").toBe(0);
      expect(Date.now() - since, "released before the app gave the connection up").toBeLessThan(9_000);
      released = true;
      connect(held!);
      await expect.poll(() => greetings).toBe(1);
    },
  };
}

const documentTime = (page: Page) => page.evaluate(() => performance.timeOrigin);

async function createItem(request: APIRequestContext, placeId: string, name: string, quantity: number) {
  const response = await request.post("/api/v1/items", { data: { place_id: placeId, name, quantity } });
  expect(response.status(), await response.text()).toBe(201);
  return (await response.json()) as { id: string };
}

async function addToCount(request: APIRequestContext, itemId: string, delta: number) {
  const response = await request.post(`/api/v1/items/${itemId}/quantity-changes`, { data: { delta } });
  expect(response.status(), await response.text()).toBe(200);
}

async function openOccurrence(request: APIRequestContext, title: string) {
  const response = await request.get("/api/v1/now");
  expect(response.status(), await response.text()).toBe(200);
  const lists = (await response.json()) as Record<string, { title: string; occurrence_id: string }[]>;
  const found = Object.values(lists)
    .filter(Array.isArray)
    .flat()
    .find((row) => row.title === title);
  return found!.occurrence_id;
}

const quantity = (page: Page, name: string) => page.getByRole("group", { name: `Quantity of ${name}` });
const thing = (page: Page, name: string) => page.locator("main li").getByRole("link", { name, exact: true });

for (const viewport of [phone, computer]) {
  signedIn.describe(`before the first hello at ${viewport.width}px`, () => {
    signedIn.use({ viewport });

    signedIn(
      "Now shows what changed in the gap, and only that household's",
      async ({ page, context, browser, baseURL }) => {
        await createTask(context.request, { title: "Old errand" });
        await createTask(context.request, { title: "Dropped elsewhere" });
        await createTask(context.request, { title: "Finished elsewhere" });
        const dropped = await openOccurrence(context.request, "Dropped elsewhere");
        const finished = await openOccurrence(context.request, "Finished elsewhere");
        const other = await newBrowserContext(browser, { baseURL });
        try {
          await createMember(other.request, { timeZone: calmTimeZone() });
          const live = await holdLive(page);
          await open(page, "/now", "Now");
          await expect(now.row(page, "Old errand")).toBeVisible();
          await expect(now.row(page, "Dropped elsewhere")).toBeVisible();
          const loaded = await documentTime(page);

          await createTask(context.request, { title: "Added in the gap" });
          await createTask(other.request, { title: "Neighbour's secret" });
          expect((await context.request.post(`/api/v1/occurrences/${dropped}/discard`)).status()).toBe(200);
          expect((await context.request.post(`/api/v1/occurrences/${finished}/complete`)).status()).toBe(200);
          await expect(now.row(page, "Added in the gap")).toHaveCount(0);
          await live.release();

          await expect(now.row(page, "Added in the gap")).toBeVisible();
          await expect(now.row(page, "Dropped elsewhere")).toHaveCount(0);
          await expect(now.row(page, "Finished elsewhere")).toHaveCount(0);
          await expect(now.row(page, "Old errand")).toBeVisible();
          await expect(page.getByText("Neighbour's secret")).toHaveCount(0);
          await expect(page.getByRole("main")).not.toContainText(blame);
          expect(await documentTime(page)).toBe(loaded);
        } finally {
          await other.close();
        }
      },
    );

    signedIn("a place in Things shows what changed in the gap", async ({ page, context }) => {
      const [garage] = await createPath(context.request, ["Garage"]);
      const bolts = await createItem(context.request, garage!, "Bolts", 1);
      const live = await holdLive(page);
      await open(page, `/things/${garage}`, "Garage");
      await expect(quantity(page, "Bolts")).toContainText("1");
      const loaded = await documentTime(page);

      await addToCount(context.request, bolts.id, 6);
      await createItem(context.request, garage!, "Glue", 2);
      await expect(thing(page, "Glue")).toHaveCount(0);
      await live.release();

      await expect(thing(page, "Glue")).toBeVisible();
      await expect(quantity(page, "Bolts")).toContainText("7");
      expect(await documentTime(page)).toBe(loaded);
    });

    signedIn("Things keeps what was typed in Find and finds what was added in the gap", async ({ page, context }) => {
      const [garage] = await createPath(context.request, ["Garage"]);
      await createItem(context.request, garage!, "Hose reel", 1);
      const live = await holdLive(page);
      await open(page, "/things", "Things");
      const find = page.getByRole("searchbox", { name: "Find a thing or a place" });
      await find.fill("hose");
      await expect(page.getByRole("main").getByText("Hose reel")).toBeVisible();

      await createItem(context.request, garage!, "Hose clamp", 3);
      await live.release();

      await expect(page.getByRole("main").getByText("Hose clamp")).toBeVisible();
      await expect(find).toHaveValue("hose");
    });

    signedIn("an item's form keeps what was typed", async ({ page, context }) => {
      const [garage] = await createPath(context.request, ["Garage"]);
      const item = await createItem(context.request, garage!, "Drill", 1);
      const live = await holdLive(page);
      await open(page, `/things/items/${item.id}`, "Edit item");
      await page.getByLabel("Name").fill("Cordless drill, typed here");
      await page.getByLabel("Notes").fill("Typed notes");
      await page.getByLabel("Keep at least").fill("4");
      const loaded = await documentTime(page);

      await addToCount(context.request, item.id, 8);
      const reread = page.waitForResponse((response) => response.url().endsWith(`/api/v1/items/${item.id}`));
      await live.release();
      await reread;

      // the field nobody typed in follows the other client's change; the typed ones stay
      await expect(page.getByLabel("Quantity", { exact: true })).toHaveValue("9");
      await expect(page.getByLabel("Name")).toHaveValue("Cordless drill, typed here");
      await expect(page.getByLabel("Notes")).toHaveValue("Typed notes");
      await expect(page.getByLabel("Keep at least")).toHaveValue("4");
      expect(await documentTime(page)).toBe(loaded);
    });

    signedIn("the new task form keeps what was typed", async ({ page, context }) => {
      const live = await holdLive(page);
      await open(page, "/tasks/new", "New task");
      const title = page.getByLabel("Title");
      await title.fill("Typed before hello");
      const loaded = await documentTime(page);

      await createRoom(context.request, "Cellar");
      const reread = page.waitForResponse((response) => response.url().endsWith("/api/v1/places"));
      await live.release();
      await reread;

      await expect(title).toHaveValue("Typed before hello");
      expect(await documentTime(page)).toBe(loaded);
    });
  });
}
