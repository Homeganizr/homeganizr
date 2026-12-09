import type { APIRequestContext, Browser, BrowserContext, Locator, Page } from "@playwright/test";
import { invite, join, waitForInviteMail } from "./invites";
import { createMember, expect, newBrowserContext, uniqueEmail, whoAmI, words } from "./support";
import { addDays, clock, computer, createRoom, createTask, householdToday, longDay, now, observeLive, openNow, phone, signedIn, undoMs, foldMs, calmTimeZone } from "./tasks";

/**
 * Filters (Who and Room) on Now, Upcoming and All tasks. Dates are counted from the household's day, read from the
 * server, so nothing depends on the machine's clock.
 */

type Joined = { id: string; name: string; context: BrowserContext; page: Page };

/** A second member of the household, joined through an invite in a browser of their own. */
async function joinMember(request: APIRequestContext, browser: Browser, name: string, viewport: { width: number; height: number }): Promise<Joined> {
  const email = uniqueEmail(name.toLowerCase().replace(/\W/g, "") || "m");
  await invite(request, name, email);
  const mail = await waitForInviteMail(email);
  const context = await newBrowserContext(browser, { viewport });
  const page = await context.newPage();
  await join(page, mail.link!);
  const id = (await whoAmI(page)).body!.member.id;
  return { id, name, context, page };
}

const form = (page: Page, name: string) => page.getByRole("form", { name, exact: true });
const key = (page: Page, name: string) => page.getByRole("radio", { name, exact: true });
/** Presses a filter key by its label, as a finger does. */
const pick = (page: Page, name: string) => page.locator("label").filter({ has: key(page, name) }).click();
const noSideScroll = (page: Page) => page.evaluate(() => document.documentElement.scrollWidth <= document.documentElement.clientWidth);
const searchOf = (page: Page) => new URL(page.url()).searchParams;
const blame = /missed|overdue|problem|unassigned|nobody has|to do|left|done so far|streak|score/i;

const sorted = async (rows: Locator) => (await rows.allTextContents()).sort();
const heading = (page: Page, name: string) => page.getByRole("heading", { level: 1, name, exact: true });
async function openTasks(page: Page, query = "") {
  await page.goto(`/tasks${query}`);
  await expect(heading(page, "All tasks")).toBeVisible();
  await expect(page.getByText("Loading the tasks…")).toHaveCount(0);
}
async function openUpcoming(page: Page, query = "") {
  await page.goto(`/upcoming${query}`);
  await expect(heading(page, "Upcoming")).toBeVisible();
  await expect(page.getByText("Loading what is coming up…")).toHaveCount(0);
}
async function openNowAt(page: Page, query = "") {
  await page.goto(`/now${query}`);
  await expect(heading(page, "Now")).toBeVisible();
  await expect(now.section(page, "Today")).toBeVisible();
}

for (const viewport of [phone, computer]) {
  signedIn.describe(`filters at ${viewport.width}px`, () => {
    signedIn.use({ viewport });

    signedIn("who and room combine, live in the address, and follow the member through the menu, Find and Sort", async ({ page, context, browser, member }) => {
      const ben = await joinMember(context.request, browser, "Ben", viewport);
      try {
        const kitchen = await createRoom(context.request, "Kitchen");
        const garage = await createRoom(context.request, "Garage");
        await createTask(context.request, { title: "Wipe counter", assigneeId: member.id, roomId: kitchen.id });
        await createTask(context.request, { title: "Sweep garage", assigneeId: ben.id, roomId: garage.id });
        await createTask(context.request, { title: "Water plants" });
        await createTask(context.request, { title: "Mend shelf", assigneeId: ben.id, roomId: kitchen.id });
        await createTask(context.request, { title: "Wash windows", roomId: kitchen.id });

        await openNow(page);
        const filters = form(page, "Filter tasks");
        await expect(filters).toBeVisible();
        // Who: Everyone, Mine, the other members, Nobody's; Room: Any room, then each room in order. Nothing counts.
        await expect(filters.getByRole("radio")).toHaveCount(4 + 3);
        const names = await filters.getByRole("radio").evaluateAll((radios) => radios.map((radio) => radio.closest("label")?.textContent?.trim()));
        expect(names).toEqual(["Everyone", "Mine", "Ben", "Nobody's", "Any room", "Kitchen", "Garage"]);
        for (const name of names) expect(name).not.toMatch(/\d/);
        await expect(key(page, "Everyone")).toBeChecked();
        await expect(key(page, "Any room")).toBeChecked();
        await expect(page.getByRole("main")).not.toContainText(blame);
        expect([...searchOf(page).keys()]).toEqual([]);

        const today = now.section(page, "Today").locator("li[data-row-id] a");
        await expect(today).toHaveCount(5);

        await pick(page, "Mine");
        await expect(today).toHaveText(["Wipe counter"]);
        expect(searchOf(page).get("who")).toBe("me");
        await pick(page, "Ben");
        await expect.poll(() => sorted(today)).toEqual(["Mend shelf", "Sweep garage"]);
        expect(searchOf(page).get("who")).toBe(ben.id);
        await pick(page, "Nobody's");
        await expect.poll(() => sorted(today)).toEqual(["Wash windows", "Water plants"]);
        expect(searchOf(page).get("who")).toBe("none");
        // together: nobody's AND in the kitchen
        await pick(page, "Kitchen");
        await expect(today).toHaveText(["Wash windows"]);
        expect(searchOf(page).get("room")).toBe(kitchen.id);
        await pick(page, "Ben");
        await expect(today).toHaveText(["Mend shelf"]);

        // reload keeps it
        await page.reload();
        await expect(key(page, "Ben")).toBeChecked();
        await expect(key(page, "Kitchen")).toBeChecked();
        await expect(today).toHaveText(["Mend shelf"]);

        // back undoes one choice at a time
        await page.goBack();
        await expect(key(page, "Nobody's")).toBeChecked();
        await expect(key(page, "Kitchen")).toBeChecked();
        await expect(today).toHaveText(["Wash windows"]);
        await page.goBack();
        await expect(key(page, "Any room")).toBeChecked();
        await expect(key(page, "Nobody's")).toBeChecked();

        // a shared link shows the same filter; who=me is the member reading it
        await openNowAt(ben.page, "?who=me");
        await expect(key(ben.page, "Mine")).toBeChecked();
        await expect(now.section(ben.page, "Today").locator("li[data-row-id] a")).toHaveCount(2);

        // by keyboard: arrow keys move through a group's keys
        await key(page, "Everyone").focus();
        await page.keyboard.press("ArrowRight");
        await expect(key(page, "Mine")).toBeChecked();
        await expect(today).toHaveText(["Wipe counter"]);
        await page.keyboard.press("ArrowRight");
        await expect(key(page, "Ben")).toBeChecked();

        // it follows the member through the menu, on Upcoming and All tasks
        await pick(page, "Kitchen");
        const menu = page.getByRole("navigation").getByRole("link", { name: "Upcoming", exact: true }).first();
        await menu.click();
        await expect(heading(page, "Upcoming")).toBeVisible();
        expect(searchOf(page).get("who")).toBe(ben.id);
        expect(searchOf(page).get("room")).toBe(kitchen.id);
        await expect(key(page, "Ben")).toBeChecked();
        await expect(key(page, "Kitchen")).toBeChecked();
        await page.getByRole("navigation").getByRole("link", { name: "All tasks", exact: true }).first().click();
        await expect(heading(page, "All tasks")).toBeVisible();
        await expect(key(page, "Ben")).toBeChecked();
        await expect(key(page, "Kitchen")).toBeChecked();
        const rows = page.locator("main li a[href^='/tasks/']:not([aria-label^='Edit'])");
        await expect(rows).toHaveCount(1);
        await expect(rows.first()).toHaveText("Mend shelf");

        // Find and Sort are the screen's own and combine with the filters
        await pick(page, "Any room");
        await expect(rows).toHaveCount(2);
        await page.getByRole("searchbox", { name: "Find" }).fill("garage");
        await expect(rows).toHaveText(["Sweep garage"]);
        await page.locator("label").filter({ has: page.getByRole("radio", { name: "A to Z", exact: true }) }).click();
        await page.getByRole("navigation").getByRole("link", { name: "Now", exact: true }).first().click();
        await expect(heading(page, "Now")).toBeVisible();
        expect(searchOf(page).get("who")).toBe(ben.id);
        expect(searchOf(page).has("q")).toBe(false);
        expect(searchOf(page).has("sort")).toBe(false);

        // the editor's way back returns to the filtered screen it was opened from
        await pick(page, "Kitchen");
        await expect(today).toHaveText(["Mend shelf"]);
        await today.first().click();
        await expect(page).toHaveURL(/\/tasks\/[0-9a-f-]+/);
        await page.getByRole("link", { name: /Back/ }).first().click();
        await expect(heading(page, "Now")).toBeVisible();
        expect(searchOf(page).get("who")).toBe(ben.id);
        expect(searchOf(page).get("room")).toBe(kitchen.id);
        await expect(today).toHaveText(["Mend shelf"]);

        // leaving through House and coming back starts again at Everyone / Any room
        await page.getByRole("link", { name: "House", exact: true }).first().click();
        await expect(heading(page, "House")).toBeVisible();
        await page.getByRole("navigation").getByRole("link", { name: "Now", exact: true }).first().click();
        await expect(heading(page, "Now")).toBeVisible();
        expect([...searchOf(page).keys()]).toEqual([]);
        expect(await noSideScroll(page)).toBe(true);
      } finally {
        await ben.context.close();
      }
    });

    signedIn("a filter that hides everything has its own words and a key that shows everything again; a list empty anyway keeps its usual words", async ({ page, context, member }) => {
      const kitchen = await createRoom(context.request, "Kitchen");
      await createRoom(context.request, "Garage");
      const today = await householdToday(context.request);
      const tomorrow = addDays(today, 1);
      await createTask(context.request, { title: "Wipe counter", assigneeId: member.id, roomId: kitchen.id });
      await createTask(context.request, { title: "Plan trip", when: { mode: "scheduledDay", date: tomorrow }, assigneeId: member.id });
      await createTask(context.request, { title: "Order tiles", when: { mode: "noDate" } });

      // Now: Garage hides everything in Today and Any time
      await openNow(page);
      await pick(page, "Garage");
      await expect(now.section(page, "Today")).toContainText("Nothing here today");
      await expect(now.section(page, "Today")).toContainText("Nothing for today matches these filters.");
      await expect(now.section(page, "Any time")).toHaveCount(0);
      await expect(page.getByRole("main")).not.toContainText(blame);
      await now.section(page, "Today").getByRole("button", { name: "Show everything", exact: true }).click();
      await expect(key(page, "Everyone")).toBeFocused();
      await expect(key(page, "Any room")).toBeChecked();
      await expect(now.title(page, "Wipe counter")).toBeVisible();
      expect([...searchOf(page).keys()]).toEqual([]);

      // Upcoming: only tomorrow has something; Nobody's hides it, and the day is not a key
      await openUpcoming(page);
      const dayKey = page.getByRole("navigation", { name: "Calendar" }).getByRole("button", { name: longDay(tomorrow), exact: true });
      await expect(page.getByRole("link", { name: "Plan trip", exact: true })).toBeVisible();
      // the small calendar is a computer-size part of the screen
      const calendar = viewport.width >= 1000;
      if (calendar) await expect(dayKey).toBeVisible();
      await pick(page, "Nobody's");
      await expect(page.getByText("Nothing coming up here")).toBeVisible();
      await expect(page.getByText("Plan trip")).toHaveCount(0);
      await expect(dayKey).toHaveCount(0);
      await page.getByRole("button", { name: "Show everything", exact: true }).click();
      await expect(page.getByRole("link", { name: "Plan trip", exact: true })).toBeVisible();
      if (calendar) await expect(dayKey).toBeVisible();

      // All tasks: Find and filter hide everything; the key empties Find, keeps Sort
      await openTasks(page);
      await page.locator("label").filter({ has: page.getByRole("radio", { name: "A to Z", exact: true }) }).click();
      await page.getByRole("searchbox", { name: "Find" }).fill("wipe");
      await pick(page, "Garage");
      await expect(page.getByText("No tasks match")).toBeVisible();
      await page.getByRole("button", { name: "Show every task", exact: true }).click();
      await expect(page.getByRole("searchbox", { name: "Find" })).toHaveValue("");
      await expect(page.getByRole("radio", { name: "A to Z", exact: true })).toBeChecked();
      await expect(key(page, "Any room")).toBeChecked();
      await expect(page.locator("main li a[href^='/tasks/']:not([aria-label^='Edit'])")).toHaveCount(3);
      // back brings the emptied Find and the filter back
      await page.goBack();
      await expect(page.getByRole("searchbox", { name: "Find" })).toHaveValue("wipe");
      await expect(key(page, "Garage")).toBeChecked();
    });

    signedIn("the Paused section is narrowed like Running, and a section left with nothing is not shown", async ({ page, context, member }) => {
      const kitchen = await createRoom(context.request, "Kitchen");
      await createTask(context.request, { title: "Run dishwasher", assigneeId: member.id });
      await createTask(context.request, { title: "Rest oven", roomId: kitchen.id });
      // a paused task is a recurring one
      const resting = await context.request.post("/api/v1/tasks", {
        data: { title: "Rest gutters", schedule: { kind: "afterCompletion", every: 1, unit: "months", firstDue: await householdToday(context.request) }, assignee_id: member.id },
      });
      expect(resting.status()).toBe(201);
      const { id } = (await resting.json()) as { id: string };
      expect((await context.request.post(`/api/v1/tasks/${id}/pause`)).status()).toBe(200);

      await openTasks(page);
      await expect(page.getByRole("region", { name: "Paused", exact: true })).toBeVisible();
      await pick(page, "Mine");
      await expect(page.getByRole("region", { name: "Paused", exact: true })).toContainText("Rest gutters");
      await expect(page.getByRole("region", { name: "Running", exact: true })).toContainText("Run dishwasher");
      await expect(page.getByRole("region", { name: "Running", exact: true })).not.toContainText("Rest oven");
      await pick(page, "Kitchen");
      await expect(page.getByRole("region", { name: "Paused", exact: true })).toHaveCount(0);
      await expect(page.getByRole("region", { name: "Running", exact: true })).toHaveCount(0);
      await expect(page.getByText("No tasks match")).toBeVisible();
    });

    signedIn("a household with nothing keeps the usual words under a filter, with no Room group and no other member", async ({ page, context }) => {
      await openNowAt(page, "?who=none");
      await expect(page.getByText("Nothing planned for today").first()).toBeVisible();
      await expect(page.getByRole("button", { name: "Show everything", exact: true })).toHaveCount(0);
      // one member, no rooms: Who has Everyone, Mine, Nobody's; no Room group at all
      await expect(form(page, "Filter tasks").getByRole("radio")).toHaveCount(3);
      await expect(page.getByText("Room", { exact: true })).toHaveCount(0);
      await expect(key(page, "Nobody's")).toBeChecked();
      await openUpcoming(page, "?who=me");
      await expect(page.getByText("Nothing coming up", { exact: true })).toBeVisible();
      await expect(page.getByRole("button", { name: "Show everything", exact: true })).toHaveCount(0);
      await openTasks(page, "?who=me");
      await expect(page.getByText("No tasks yet")).toBeVisible();
      void context;
    });

    signedIn("a member removed or a room deleted while the filter is open goes back to Everyone / Any room, without a note; a stale link does too", async ({ page, context, browser }) => {
      const ben = await joinMember(context.request, browser, "Ben", viewport);
      try {
        const attic = await createRoom(context.request, "Attic");
        await createRoom(context.request, "Cellar");
        await createTask(context.request, { title: "Dust beams", assigneeId: ben.id, roomId: attic.id });
        await createTask(context.request, { title: "Count jars" });

        await openNowAt(page, `?who=${ben.id}&room=${attic.id}`);
        const live = observeLive(page);
        await page.reload();
        await expect(now.section(page, "Today")).toBeVisible();
        await live.connected();
        await expect(now.title(page, "Dust beams")).toBeVisible();
        await expect(now.title(page, "Count jars")).toHaveCount(0);

        // the room goes: Any room, the member filter stays, the address loses the room
        expect((await context.request.delete(`/api/v1/rooms/${attic.id}`)).status()).toBe(204);
        await expect(key(page, "Any room")).toBeChecked();
        await expect(key(page, "Ben")).toBeChecked();
        await expect(page).not.toHaveURL(/room=/);
        await expect(now.title(page, "Dust beams")).toBeVisible();

        // the member goes: Everyone, address clean, both tasks shown, no alert
        expect((await context.request.delete(`/api/v1/members/${ben.id}`)).status()).toBe(204);
        await expect(key(page, "Everyone")).toBeChecked();
        await expect(page).not.toHaveURL(/who=/);
        await expect(key(page, "Ben")).toHaveCount(0);
        await expect(now.title(page, "Count jars")).toBeVisible();
        await expect(now.title(page, "Dust beams")).toBeVisible();
        await expect(page.getByRole("alert").filter({ hasText: /\S/ })).toHaveCount(0);

        // a stale link opened directly, on each screen
        const gone = "00000000-0000-4000-8000-000000000001";
        for (const [path, ready] of [
          ["/now", () => expect(now.section(page, "Today")).toBeVisible()],
          ["/upcoming", () => expect(heading(page, "Upcoming")).toBeVisible()],
          ["/tasks", () => expect(heading(page, "All tasks")).toBeVisible()],
        ] as const) {
          await page.goto(`${path}?who=${ben.id}&room=${gone}`);
          await ready();
          await expect(page).not.toHaveURL(/who=|room=/);
          await expect(key(page, "Everyone")).toBeChecked();
          await expect(page.getByRole("alert").filter({ hasText: /\S/ })).toHaveCount(0);
        }
        // nonsense is cleaned the same way
        await page.goto("/now?who=banana&room=%00");
        await expect(page).not.toHaveURL(/who=|room=/);
      } finally {
        await ben.context.close();
      }
    });

    /** Ben's window sets who has a task (the task's day stays today). */
    async function putAs(ben: Joined, taskId: string, title: string, assignee?: string) {
      const today = await householdToday(ben.context.request);
      const response = await ben.context.request.put(`/api/v1/tasks/${taskId}`, {
        data: { title, schedule: { kind: "oneOff", when: { mode: "scheduledDay", date: today } }, ...(assignee ? { assignee_id: assignee } : {}) },
      });
      expect(response.status(), await response.text()).toBe(200);
    }

    signedIn("a task reassigned by another member joins and leaves the filtered list live", async ({ page, context, browser, member }) => {
      const ben = await joinMember(context.request, browser, "Ben", viewport);
      try {
        await createTask(context.request, { title: "Row the boat", assigneeId: member.id });
        const sails = await createTask(context.request, { title: "Fold sails", assigneeId: ben.id });

        const live = observeLive(page);
        await page.goto("/now?who=me");
        await expect(now.title(page, "Row the boat")).toBeVisible();
        await live.connected();
        await expect(now.title(page, "Fold sails")).toHaveCount(0);

        await putAs(ben, sails.id, "Fold sails", member.id);
        await expect(now.title(page, "Fold sails")).toBeVisible();
        await putAs(ben, sails.id, "Fold sails");
        await expect(now.title(page, "Fold sails")).toHaveCount(0);
        // under Nobody's it is there now
        await pick(page, "Nobody's");
        await expect(now.title(page, "Fold sails")).toBeVisible();
        await putAs(ben, sails.id, "Fold sails", ben.id);
        await expect(now.title(page, "Fold sails")).toHaveCount(0);
      } finally {
        await ben.context.close();
      }
    });

    signedIn("a row waiting out Undo stays under a filter that no longer matches it", async ({ page, context, browser, member }) => {
      const ben = await joinMember(context.request, browser, "Ben", viewport);
      try {
        const rowing = await createTask(context.request, { title: "Row the boat", assigneeId: member.id });
        await clock.install(page);
        const live = observeLive(page);
        await page.goto("/now?who=me");
        await expect(now.title(page, "Row the boat")).toBeVisible();
        await live.connected();
        await clock.freeze(page);

        await now.check(page, "Row the boat").click();
        await expect(now.undoDone(page, "Row the boat")).toBeVisible();
        await putAs(ben, rowing.id, "Row the boat", ben.id);
        await expect(now.undoDone(page, "Row the boat")).toBeVisible();
        await expect(key(page, "Mine")).toBeChecked();
        await clock.advance(page, undoMs + foldMs);
        await expect(now.row(page, "Row the boat")).toHaveCount(0);
      } finally {
        await ben.context.close();
      }
    });
  });
}

signedIn.describe("filters: names, households apart, languages", () => {
  signedIn.use({ viewport: phone });

  signedIn("long member and room names stay on a key and the page does not scroll sideways; another household's members and rooms never appear", async ({ page, context, browser }) => {
    const longName = "Bartholomew Maximilian Featherstonehaugh-Cholmondeley the Third";
    const longRoom = "Long room behind the garden shed";
    const ben = await joinMember(context.request, browser, longName.slice(0, 70), phone);
    try {
      await createRoom(context.request, longRoom);
      await createTask(context.request, { title: "Check the shed", assigneeId: ben.id });

      // a second household, with its own member and room
      const other = await newBrowserContext(browser, { viewport: phone });
      try {
        const stranger = await createMember(other.request, { name: "Stranger", timeZone: calmTimeZone() });
        const foreignRoom = await createRoom(other.request, "Foreign room");
        const foreignPage = await other.newPage();
        await foreignPage.goto("/now");
        await expect(now.section(foreignPage, "Today")).toBeVisible();

        for (const open of [() => openNowAt(page), () => openUpcoming(page), () => openTasks(page)]) {
          await open();
          await expect(key(page, longName.slice(0, 70))).toBeAttached();
          await expect(key(page, longRoom)).toBeAttached();
          await expect(page.getByText("Stranger")).toHaveCount(0);
          await expect(page.getByText("Foreign room")).toHaveCount(0);
          expect(await noSideScroll(page)).toBe(true);
        }

        // the other household's ids mean nothing here: cleaned like any gone member or room
        await page.goto(`/now?who=${stranger.id}&room=${foreignRoom.id}`);
        await expect(now.section(page, "Today")).toBeVisible();
        await expect(page).not.toHaveURL(/who=|room=/);
        await expect(now.title(page, "Check the shed")).toBeVisible();
      } finally {
        await other.close();
      }
    } finally {
      await ben.context.close();
    }
  });

  for (const language of ["fr", "es"] as const) {
    signedIn(`the keys in ${language} fit the phone on Now, Upcoming and All tasks`, async ({ page, context, browser }) => {
      expect((await context.request.patch("/api/v1/me", { data: { language } })).status()).toBe(200);
      const ben = await joinMember(context.request, browser, "Ben", phone);
      try {
        await createRoom(context.request, "Cuisine");
        await createTask(context.request, { title: "Essuyer", assigneeId: ben.id });
        for (const open of [() => page.goto("/now"), () => page.goto("/upcoming"), () => page.goto("/tasks")]) {
          await open();
          await expect(page.getByRole("radio", { name: words(language, "filters.everyone"), exact: true })).toBeAttached();
          await expect(page.getByRole("radio", { name: words(language, "filters.anyRoom"), exact: true })).toBeAttached();
          await expect(page.getByRole("radio", { name: words(language, "filters.nobodys"), exact: true })).toBeAttached();
          await expect(page.getByRole("radio", { name: words(language, "filters.mine"), exact: true })).toBeAttached();
          expect(await noSideScroll(page)).toBe(true);
        }
        // the filtered empty state is worded in the language too
        await page.goto("/now");
        await page.locator("label").filter({ has: page.getByRole("radio", { name: words(language, "filters.nobodys"), exact: true }) }).click();
        await page.locator("label").filter({ has: page.getByRole("radio", { name: "Cuisine", exact: true }) }).click();
        await expect(page.getByText(words(language, "screens.now.filteredTitle")).first()).toBeVisible();
        await expect(page.getByRole("button", { name: words(language, "filters.showEverything"), exact: true }).first()).toBeVisible();
        expect(await noSideScroll(page)).toBe(true);
              } finally {
        await ben.context.close();
      }
    });
  }
});
