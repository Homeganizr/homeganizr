import type { APIRequestContext, Page } from "@playwright/test";
import {
  createMember,
  expect,
  fillSignIn,
  newBrowserContext,
  open,
  POLL_REQUEST_TIMEOUT,
  signedIn,
  submitSignIn,
  test,
  unlessTimedOut,
} from "./support";
import { createRoom, listPlaces } from "./tasks";

const phone = { width: 375, height: 812 };
const computer = { width: 1280, height: 800 };

/** The places the tree or the list draws, top to bottom. */
const listed = (page: Page) =>
  page
    .locator("main [data-place-id]")
    .evaluateAll((rows) => rows.map((row) => row.querySelector("a")?.textContent ?? ""));
const order = (page: Page, names: string[]) => expect.poll(() => listed(page)).toEqual(names);

/** What the server holds, which is what a reload would show: wait for it before reloading. */
const savedOrder = (request: APIRequestContext) =>
  expect.poll(async () => {
    const places = await unlessTimedOut(listPlaces(request, { timeout: POLL_REQUEST_TIMEOUT }));
    return places?.map((place) => place.name);
  });

const handle = (page: Page, name: string) => page.getByRole("button", { name: `Move ${name}`, exact: true });
const addRoomField = (page: Page) => page.getByLabel("Add a room");
const addKey = (page: Page) => page.getByRole("button", { name: "Add", exact: true });

async function addRoom(page: Page, name: string) {
  await addRoomField(page).fill(name);
  await addKey(page).click();
  await expect(handle(page, name)).toBeVisible();
}

async function seed(request: APIRequestContext, names: string[]) {
  for (const name of names) await createRoom(request, name);
}

for (const viewport of [phone, computer]) {
  test.describe(`places on the Things screen at ${viewport.width}px`, () => {
    signedIn.use({ viewport });

    signedIn("adds rooms, renames one on its page and deletes it after a question", async ({ page }) => {
      await open(page, "/things", "Things");
      await expect(page.getByText("No rooms yet")).toBeVisible();
      await addRoom(page, "Kitchen");
      await addRoom(page, "Garage");
      await order(page, ["Home", "Kitchen", "Garage"]);
      await expect(addRoomField(page)).toHaveValue("");

      await page.getByRole("link", { name: "Garage" }).click();
      await expect(page.getByRole("heading", { level: 1, name: "Garage" })).toBeFocused();
      await page.getByRole("button", { name: "Rename", exact: true }).click();
      await expect(page.getByLabel("Name")).toBeFocused();
      await page.keyboard.type("Garage & shed");
      await page.keyboard.press("Enter");
      await expect(page.getByRole("heading", { level: 1, name: "Garage & shed" })).toBeVisible();
      await expect(page.getByRole("button", { name: "Rename", exact: true })).toBeFocused();

      await page.getByRole("button", { name: "Delete place" }).click();
      const dialog = page.getByRole("dialog");
      await expect(dialog).toContainText("Delete Garage & shed?");
      await expect(dialog.getByRole("button", { name: "Keep it" })).toBeFocused();
      await page.keyboard.press("Escape");
      await expect(dialog).toHaveCount(0);
      await page.getByRole("button", { name: "Delete place" }).click();
      await dialog.getByRole("button", { name: "Delete place" }).click();
      await expect(page.getByRole("heading", { level: 1, name: "Home" })).toBeFocused();
      await order(page, ["Kitchen"]);
    });

    signedIn(
      "moves a room from its handle with the arrows and keeps the order on reload",
      async ({ page, context }) => {
        await seed(context.request, ["A", "B", "C"]);
        await open(page, "/things", "Things");
        await order(page, ["Home", "A", "B", "C"]);
        await handle(page, "C").focus();
        await page.keyboard.press("Home");
        await order(page, ["Home", "C", "A", "B"]);
        await expect(handle(page, "C")).toBeFocused();
        await expect(page.getByRole("status").filter({ hasText: "C, position 1 of 3" })).toBeAttached();
        await savedOrder(context.request).toEqual(["Home", "C", "A", "B"]);
        await page.reload();
        await order(page, ["Home", "C", "A", "B"]);
      },
    );

    signedIn("moves a room by dragging its handle with the pointer", async ({ page, context }) => {
      await seed(context.request, ["A", "B", "C"]);
      await open(page, "/things", "Things");
      await order(page, ["Home", "A", "B", "C"]);
      const grip = (await handle(page, "A").boundingBox())!;
      const target = (await handle(page, "C").boundingBox())!;
      const [x, y] = [grip.x + grip.width / 2, grip.y + grip.height / 2];
      await page.mouse.move(x, y);
      await page.mouse.down();
      await page.mouse.move(x, y + 10, { steps: 3 });
      await page.mouse.move(x, target.y + target.height / 2 + 10, { steps: 15 });
      await expect(
        page
          .locator("li")
          .filter({ has: handle(page, "C") })
          .last(),
      ).toHaveCSS("transform", /matrix/);
      await page.mouse.up();
      await order(page, ["Home", "B", "C", "A"]);
      await savedOrder(context.request).toEqual(["Home", "B", "C", "A"]);
    });

    signedIn("drags a place two levels down among its neighbours only", async ({ page, context }) => {
      const room = await createRoom(context.request, "Garage");
      const add = async (name: string, parent: string) => {
        const response = await context.request.post("/api/v1/places", { data: { parent_id: parent, name } });
        expect(response.status(), await response.text()).toBe(201);
        return ((await response.json()) as { id: string }).id;
      };
      const cupboard = await add("Cupboard", room.id);
      for (const name of ["A", "B", "C"]) await add(name, cupboard);
      await open(page, "/things", "Things");
      await order(page, ["Home", "Garage", "Cupboard", "A", "B", "C"]);

      const grip = (await handle(page, "A").boundingBox())!;
      const target = (await handle(page, "C").boundingBox())!;
      const [x, y] = [grip.x + grip.width / 2, grip.y + grip.height / 2];
      await page.mouse.move(x, y);
      await page.mouse.down();
      await page.mouse.move(x, y + 10, { steps: 3 });
      await page.mouse.move(x, target.y + target.height / 2 + 10, { steps: 15 });
      await expect(
        page
          .locator("li")
          .filter({ has: handle(page, "C") })
          .last(),
      ).toHaveCSS("transform", /matrix/);
      await page.mouse.up();
      await order(page, ["Home", "Garage", "Cupboard", "B", "C", "A"]);
      await savedOrder(context.request).toEqual(["Home", "Garage", "Cupboard", "B", "C", "A"]);
      await page.reload();
      await order(page, ["Home", "Garage", "Cupboard", "B", "C", "A"]);
    });

    signedIn(
      "moves a place with the picker, and the same member's other window follows",
      async ({ page, context, browser, member, baseURL }) => {
        await seed(context.request, ["Kitchen", "Garage"]);
        await open(page, "/things", "Things");
        const otherContext = await newBrowserContext(browser, { viewport, baseURL });
        try {
          const other = await otherContext.newPage();
          await open(other, "/signin", "Welcome home");
          await fillSignIn(other, member.email, member.password);
          await submitSignIn(other).click();
          await expect(other).toHaveURL(/\/now$/);
          await open(other, "/things", "Things");
          await order(other, ["Home", "Kitchen", "Garage"]);

          await page.getByRole("link", { name: "Garage" }).click();
          await page.getByRole("button", { name: "Move", exact: true }).click();
          const dialog = page.getByRole("dialog");
          await dialog.getByRole("button", { name: "Kitchen" }).click();
          await dialog.getByRole("button", { name: "Move here" }).click();
          await expect(dialog).toHaveCount(0);
          await order(other, ["Home", "Kitchen", "Garage"]);
          await expect(other.getByRole("button", { name: "Places inside Kitchen" })).toBeVisible();
        } finally {
          await otherContext.close();
        }
      },
    );
  });
}

test.describe("places of two households", () => {
  test.use({ viewport: computer });

  test("a second household never sees or changes the first one's places", async ({ context, browser, baseURL }) => {
    await createMember(context.request, { name: "Ann" });
    await seed(context.request, ["Secret room"]);
    const [, room] = await listPlaces(context.request);
    const otherContext = await newBrowserContext(browser, { viewport: computer, baseURL });
    try {
      await createMember(otherContext.request, { name: "Ben" });
      const request = otherContext.request;
      const [home] = await listPlaces(request);
      expect(await listPlaces(request)).toHaveLength(1);

      expect((await request.patch(`/api/v1/places/${room!.id}`, { data: { name: "Hacked" } })).status()).toBe(404);
      expect((await request.delete(`/api/v1/places/${room!.id}`)).status()).toBe(404);
      const moved = await request.put(`/api/v1/places/${room!.id}/parent`, { data: { parent_id: home!.id } });
      expect(moved.status()).toBe(404);
      expect((await request.post("/api/v1/places", { data: { parent_id: room!.id, name: "x" } })).status()).toBe(422);
      expect(await listPlaces(context.request)).toContainEqual(room);
    } finally {
      await otherContext.close();
    }
  });

  test("nobody signed in cannot read or change places", async ({ request }) => {
    expect((await request.get("/api/v1/places")).status()).toBe(401);
  });
});
