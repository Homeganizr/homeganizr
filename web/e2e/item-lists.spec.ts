import type { APIRequestContext, Browser, Page } from "@playwright/test";
import { callTool, makeToken } from "./agents";
import { createPath } from "./places";
import {
  createMember,
  expect,
  newBrowserContext,
  open,
  test,
  type Member,
  words,
  pressTab,
  POLL_REQUEST_TIMEOUT,
  unlessTimedOut,
} from "./support";
import {
  addDays,
  calmTimeZone,
  computer,
  createRoom,
  householdToday,
  listPlaces,
  observeLive,
  phone,
  shortDay,
  signedIn,
  signInAs,
} from "./tasks";

/** The two lists of things to look at. Every date is counted from the household's day, in a zone far from midnight. */

const heading = (page: Page, name: string) => page.getByRole("heading", { level: 1, name, exact: true });
const row = (page: Page, name: string) =>
  page.locator("main li").filter({ has: page.getByRole("link", { name, exact: true }) });
const names = (page: Page) => page.locator("main li a");
const tab = (page: Page, name: "Expiring soon" | "Running low") =>
  page.getByRole("navigation", { name: "Lists" }).getByRole("link", { name, exact: true });
const plus = (page: Page, name: string) => page.getByRole("button", { name: `One more ${name}`, exact: true });

async function createItem(
  request: APIRequestContext,
  placeId: string,
  item: { name: string; quantity?: number; minimum?: number; expires_on?: string },
) {
  const response = await request.post("/api/v1/items", { data: { place_id: placeId, ...item } });
  expect(response.status(), await response.text()).toBe(201);
  return (await response.json()) as { id: string };
}

async function quantityOf(request: APIRequestContext, id: string, options?: { timeout: number }) {
  const response = await request.get(`/api/v1/items/${id}`, options);
  expect(response.status(), await response.text()).toBe(200);
  return ((await response.json()) as { quantity?: number }).quantity;
}

const polledQuantity = (request: APIRequestContext, id: string) =>
  unlessTimedOut(quantityOf(request, id, { timeout: POLL_REQUEST_TIMEOUT }));

async function secondWindow(browser: Browser, baseURL: string | undefined, member: Member, viewport: typeof phone) {
  const context = await newBrowserContext(browser, { viewport, baseURL });
  const page = await context.newPage();
  const live = observeLive(page);
  await signInAs(page, member);
  return { context, page, live };
}

for (const viewport of [phone, computer]) {
  const touch = viewport === phone;

  signedIn.describe(`lists of things at ${viewport.width}px`, () => {
    signedIn.use({ viewport, hasTouch: touch });

    signedIn("says so when nothing is on either list", async ({ page }) => {
      await open(page, "/things", "Things");
      await tab(page, "Expiring soon").click();
      await expect(heading(page, "Expiring soon")).toBeVisible();
      await expect(tab(page, "Expiring soon")).toHaveAttribute("aria-current", "page");
      await expect(page.getByText("No dates coming up")).toBeVisible();

      await tab(page, "Running low").click();
      await expect(heading(page, "Running low")).toBeVisible();
      await expect(tab(page, "Running low")).toHaveAttribute("aria-current", "page");
      await expect(page.getByText("Nothing running low")).toBeVisible();

      await page.goBack();
      await expect(heading(page, "Expiring soon")).toBeVisible();
      await page.getByRole("main").getByRole("link", { name: "Things" }).click();
      await expect(heading(page, "Things")).toBeVisible();
    });

    signedIn(
      "lists what expires within seven days or has passed, nearest first, and opens a row",
      async ({ page, context }) => {
        const [, shelf] = await createPath(context.request, ["Garage", "Top shelf"]);
        const today = await householdToday(context.request);
        const add = (name: string, days: number | null, quantity?: number) =>
          createItem(context.request, shelf!, {
            name,
            quantity,
            ...(days === null ? {} : { expires_on: addDays(today, days) }),
          });
        const milk = await add("Milk", 7, 2);
        await add("Eggs", 8);
        await add("Yoghurt", -1);
        await add("Ham", 0);
        await add("Paint", -400);
        await add("Hammer", null);

        await open(page, "/things", "Things");
        await tab(page, "Expiring soon").click();
        await expect(names(page)).toHaveText(["Paint", "Yoghurt", "Ham", "Milk"]);
        await expect(row(page, "Paint")).toContainText(`Expired ${shortDay(addDays(today, -400), today)}`);
        await expect(row(page, "Yoghurt")).toContainText(`Expired ${shortDay(addDays(today, -1), today)}`);
        await expect(row(page, "Ham")).toContainText(`Expires today, ${shortDay(today, today)}`);
        await expect(row(page, "Milk")).toContainText(`Expires ${shortDay(addDays(today, 7), today)}`);
        await expect(row(page, "Milk")).toContainText("Quantity: 2");
        await expect(row(page, "Ham")).not.toContainText("Quantity");
        await expect(row(page, "Milk")).toContainText("Home › Garage › Top shelf");

        await row(page, "Milk").getByRole("link", { name: "Milk" }).click();
        await expect(heading(page, "Top shelf")).toBeVisible();
        await expect(page).toHaveURL(new RegExp(`${shelf}\\?mark=${milk.id}$`));
        await expect(page.getByRole("link", { name: "Milk", exact: true })).toBeFocused();
        await expect(row(page, "Milk")).toContainText("Highlighted");
        await page.goBack();
        await expect(heading(page, "Expiring soon")).toBeVisible();
      },
    );

    signedIn(
      "takes an item off Running low when it reaches its minimum, and a quick second press counts nothing",
      async ({ page, context }) => {
        const [garage] = await createPath(context.request, ["Garage"]);
        const batteries = await createItem(context.request, garage!, { name: "Batteries", quantity: 1, minimum: 2 });
        const sponges = await createItem(context.request, garage!, { name: "Sponges", quantity: 0, minimum: 5 });
        await createItem(context.request, garage!, { name: "Tape", quantity: 2, minimum: 2 });
        await createItem(context.request, garage!, { name: "Glue", quantity: 1 });
        const sent: string[] = [];
        page.on("request", (request) => {
          if (request.url().includes("/quantity-changes")) sent.push(request.url());
        });
        await open(page, "/things/lists?tab=low", "Running low");
        await expect(names(page)).toHaveText(["Batteries", "Sponges"]);
        await expect(row(page, "Batteries")).toContainText("1 left, keep at least 2");

        const box = (await plus(page, "Batteries").boundingBox())!;
        const at = [box.x + box.width / 2, box.y + box.height / 2] as const;
        const press = () => (touch ? page.touchscreen.tap(...at) : page.mouse.click(...at));
        await press();
        // Watched every frame: the second press has to land within the moment the keys ignore it.
        await page.waitForFunction(
          () => ![...document.querySelectorAll("main li a")].some((a) => a.textContent === "Batteries"),
          undefined,
          { polling: "raf" },
        );
        await press();
        await expect.poll(() => polledQuantity(context.request, batteries.id)).toBe(2);
        await expect(names(page)).toHaveText(["Sponges"]);
        await expect(
          page.getByRole("status").filter({ hasText: "Batteries is no longer on the list." }),
        ).toBeAttached();
        // Longer than a run of presses waits before it is sent: nothing was counted on the row that moved up.
        await page.waitForTimeout(1500);
        expect(sent).toHaveLength(1);
        expect(await quantityOf(context.request, sponges.id)).toBe(0);

        await press();
        await expect.poll(() => polledQuantity(context.request, sponges.id)).toBe(1);
        await expect(row(page, "Sponges")).toContainText("1 left, keep at least 5");
      },
    );

    signedIn("is used with the keyboard alone", async ({ page, context }) => {
      const [garage] = await createPath(context.request, ["Garage"]);
      await createItem(context.request, garage!, { name: "Batteries", quantity: 1, minimum: 2 });
      await createItem(context.request, garage!, { name: "Sponges", quantity: 0, minimum: 5 });
      await open(page, "/things", "Things");

      await tab(page, "Running low").focus();
      await page.keyboard.press("Enter");
      await expect(heading(page, "Running low")).toBeFocused();
      await expect(plus(page, "Batteries")).toBeVisible();
      for (let step = 0; step < 6 && !(await plus(page, "Batteries").evaluate((e) => e === document.activeElement));) {
        await pressTab(page);
        step++;
      }
      await expect(plus(page, "Batteries")).toBeFocused();
      await page.keyboard.press("Enter");
      await expect(row(page, "Batteries")).toHaveCount(0);
      // The keyboard stays in the list, on the row that is left, and not on a key that would count.
      await expect(page.getByRole("link", { name: "Sponges", exact: true })).toBeFocused();
      await page.keyboard.press("Enter");
      await expect(heading(page, "Garage")).toBeVisible();
    });

    signedIn("a second window follows both lists", async ({ page, context, browser, member, baseURL }) => {
      const [garage] = await createPath(context.request, ["Garage"]);
      const kitchen = await createRoom(context.request, "Kitchen");
      const today = await householdToday(context.request);
      const milk = await createItem(context.request, garage!, { name: "Milk", expires_on: addDays(today, 8) });
      const tape = await createItem(context.request, garage!, { name: "Tape", quantity: 3, minimum: 3 });
      const other = await secondWindow(browser, baseURL, member, viewport);
      try {
        await open(other.page, "/things/lists", "Expiring soon");
        await expect(other.page.getByText("No dates coming up")).toBeVisible();
        await other.live.connected();

        const patch = async (id: string, data: object) => {
          const response = await context.request.patch(`/api/v1/items/${id}`, { data });
          expect(response.status(), await response.text()).toBe(200);
        };
        await patch(milk.id, { expires_on: addDays(today, 2) });
        await expect(row(other.page, "Milk")).toContainText("Home › Garage");

        const moved = await context.request.put(`/api/v1/items/${milk.id}/place`, { data: { place_id: kitchen.id } });
        expect(moved.status(), await moved.text()).toBe(200);
        await expect(row(other.page, "Milk")).toContainText("Home › Kitchen");

        await patch(milk.id, { no_expiry: true });
        await expect(other.page.getByText("No dates coming up")).toBeVisible();

        await tab(other.page, "Running low").click();
        await expect(other.page.getByText("Nothing running low")).toBeVisible();
        // The other member counts on the place's own screen.
        await open(page, `/things/${garage}`, "Garage");
        await page.getByRole("button", { name: "One fewer Tape", exact: true }).click();
        await expect(row(other.page, "Tape")).toContainText("2 left, keep at least 3");
        await plus(page, "Tape").click();
        await expect(other.page.getByText("Nothing running low")).toBeVisible();
        await expect.poll(() => polledQuantity(context.request, tape.id)).toBe(3);
      } finally {
        await other.context.close();
      }
    });
  });
}

test.describe("the lists in another language and for an agent", () => {
  for (const [language, home] of [
    ["fr", "Maison"],
    ["es", "Casa"],
  ] as const) {
    test(`a household started in ${language} has ${home} at the top of every path`, async ({ context, page }) => {
      await createMember(context.request, { language, timeZone: calmTimeZone() });
      expect((await listPlaces(context.request))[0]!.name).toBe(home);
      const [garage] = await createPath(context.request, ["Garage"]);
      await createItem(context.request, garage!, { name: "Vis", quantity: 0, minimum: 1 });
      await open(page, "/things/lists?tab=low", words(language, "lists.low"));
      await expect(row(page, "Vis")).toContainText(`${home} › Garage`);
      await page.getByRole("link", { name: words(language, "lists.expiring"), exact: true }).click();
      await expect(page.getByText(words(language, "lists.expiringEmptyTitle"))).toBeVisible();
    });
  }

  test("an agent reads both lists, each item with its path", async ({ context, request }) => {
    await createMember(context.request, { timeZone: calmTimeZone() });
    const [garage] = await createPath(context.request, ["Garage"]);
    const today = await householdToday(context.request);
    await createItem(context.request, garage!, { name: "Milk", expires_on: today });
    await createItem(context.request, garage!, { name: "Tape", quantity: 1, minimum: 3 });
    const made = await makeToken(context.request, { access: "read" });
    const path = [{ name: "Home" }, { name: "Garage" }];

    const expiring = await callTool(request, made.secret, "list_expiring_items");
    expect(expiring.isError).toBe(false);
    expect(expiring.data).toMatchObject({ today, more: false, items: [{ name: "Milk", path }] });
    const low = await callTool(request, made.secret, "list_low_items");
    expect(low.isError).toBe(false);
    expect(low.data).toMatchObject({ more: false, items: [{ name: "Tape", quantity: 1, minimum: 3, path }] });
  });
});
