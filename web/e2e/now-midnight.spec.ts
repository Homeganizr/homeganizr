import type { components } from "../src/api/gen/schema";
import { createMember, expect, test, words } from "./support";
import { clock, computer, phone } from "./tasks";

const cases = [
  {
    language: "en", viewport: phone, timeZone: "America/New_York",
    start: "2026-03-08T05:00:00Z", midnight: "2026-03-09T04:00:00Z",
    before: "2026-03-08", after: "2026-03-09",
    beforeLabel: "Sunday 8 March 2026", afterLabel: "Monday 9 March 2026",
  },
  {
    language: "fr", viewport: computer, timeZone: "America/New_York",
    start: "2026-11-01T04:00:00Z", midnight: "2026-11-02T05:00:00Z",
    before: "2026-11-01", after: "2026-11-02",
    beforeLabel: "dimanche 1er novembre 2026", afterLabel: "lundi 2 novembre 2026",
  },
  {
    language: "es", viewport: phone, timeZone: "America/New_York",
    start: "2026-03-08T05:00:00Z", midnight: "2026-03-09T04:00:00Z",
    before: "2026-03-08", after: "2026-03-09",
    beforeLabel: "domingo 8 de marzo de 2026", afterLabel: "lunes 9 de marzo de 2026",
  },
  {
    // Go accepts this zone, which some browsers' Intl databases omit.
    language: "en", viewport: computer, timeZone: "Factory", refreshAllowance: 15_000,
    start: "2026-03-08T23:59:05Z", midnight: "2026-03-09T00:00:00Z",
    before: "2026-03-08", after: "2026-03-09",
    beforeLabel: "Sunday 8 March 2026", afterLabel: "Monday 9 March 2026",
  },
  {
    language: "en", viewport: computer, timeZone: "America/St_Johns",
    start: "2009-11-01T02:25:00Z", midnight: "2009-11-01T02:30:00Z",
    before: "2009-10-31", after: "2009-11-01",
    beforeLabel: "Saturday 31 October 2009", afterLabel: "Sunday 1 November 2009",
  },
  {
    language: "en", viewport: phone, timeZone: "America/Santiago",
    start: "2026-09-06T03:55:00Z", midnight: "2026-09-06T04:00:00Z",
    before: "2026-09-05", after: "2026-09-06",
    beforeLabel: "Saturday 5 September 2026", afterLabel: "Sunday 6 September 2026",
  },
] as const;

for (const scenario of cases) {
  const { language, viewport, timeZone, start, midnight, before, after, beforeLabel, afterLabel } = scenario;
  test.describe(`Now at household midnight (${timeZone}, ${language}, ${viewport.width}px)`, () => {
    test.use({ viewport, timezoneId: "UTC" });

    test("refreshes the date and sections without a task event", async ({ context, page }) => {
      await createMember(context.request, { language, timeZone });

      // An open, quiet connection and two server snapshots of the same occurrences.
      await page.routeWebSocket("**/api/v1/live", (socket) => socket.send(JSON.stringify({ type: "hello", version: "dev" })));
      const planned: components["schemas"]["NowEntry"] = {
        task_id: "10000000-0000-4000-8000-000000000001",
        occurrence_id: "10000000-0000-4000-8000-000000000002",
        title: "Water the plants", date: before,
        schedule: { kind: "oneOff", when: { mode: "scheduledDay", date: before } },
      };
      const deadline: components["schemas"]["NowEntry"] = {
        task_id: "10000000-0000-4000-8000-000000000003",
        occurrence_id: "10000000-0000-4000-8000-000000000004",
        title: "Return the library book", date: after,
        schedule: { kind: "oneOff", when: { mode: "deadline", date: after } },
      };
      const boundary = Date.parse(midnight);
      let reads = 0;
      await page.route("**/api/v1/now", async (route) => {
        reads++;
        const turned = (await page.evaluate(() => Date.now())) >= boundary;
        const snapshot: components["schemas"]["Now"] = turned
          ? { today: after, due_today: [deadline], still_open: [planned], any_time: [] }
          : { today: before, due_today: [planned], still_open: [], any_time: [deadline] };
        await route.fulfill({ json: snapshot });
      });

      await page.clock.install({ time: new Date(start) });
      await page.goto("/now");
      const today = page.getByRole("region", { name: words(language, "screens.now.todaySection") });
      const stillOpen = page.getByRole("region", { name: words(language, "screens.now.openSection") });
      const anyTime = page.getByRole("region", { name: words(language, "screens.now.anySection") });
      await expect(page.getByText(beforeLabel, { exact: true })).toBeVisible();
      await expect(today.getByRole("link", { name: planned.title })).toBeVisible();
      await expect(anyTime.getByRole("link", { name: deadline.title })).toBeVisible();
      if (timeZone === "America/New_York") {
        await today.getByRole("checkbox").focus();
        await page.keyboard.press("Tab");
        await expect(today.getByRole("link", { name: planned.title })).toBeFocused();
      }

      // The New York days last 23 and 25 hours. UTC midnight passes before either household boundary.
      await clock.freeze(page);
      const remaining = boundary - await page.evaluate(() => Date.now());
      await page.clock.fastForward(remaining - 1_000);
      await expect(page.getByText(beforeLabel, { exact: true })).toBeVisible();
      expect(reads).toBe(1);

      await page.clock.runFor(1_000 + ("refreshAllowance" in scenario ? scenario.refreshAllowance : 0));
      await page.clock.resume();
      await expect(page.getByText(afterLabel, { exact: true })).toBeVisible();
      await expect(today.getByRole("link", { name: deadline.title })).toBeVisible();
      await expect(stillOpen.getByRole("link", { name: planned.title })).toBeVisible();
      if (timeZone === "America/New_York") {
        await expect(stillOpen.getByRole("link", { name: planned.title })).toBeFocused();
      }
      await expect(anyTime).toHaveCount(0);
      expect(reads).toBe(2);
    });
  });
}

for (const sendDate of [true, false]) {
  test(`Now recovers from a fast device clock ${sendDate ? "with HTTP Date" : "without HTTP Date"}`, async ({ context, page }) => {
    await createMember(context.request, { timeZone: "America/Phoenix" });
    await page.routeWebSocket("**/api/v1/live", (socket) => socket.send(JSON.stringify({ type: "hello", version: "dev" })));

    const before = "2026-12-02";
    const after = "2026-12-03";
    const midnight = Date.parse(`${after}T07:00:00Z`);
    let serverTime = midnight - 5 * 60_000;
    await page.addInitScript(() => {
      const fetch = window.fetch;
      let nowReads = 0;
      window.fetch = (input, init) => {
        if (input instanceof Request && new URL(input.url).pathname === "/api/v1/now") {
          Reflect.set(window, "nowReads", ++nowReads);
        }
        return fetch(input, init);
      };
    });
    const browserReads = () => page.evaluate(() => Reflect.get(window, "nowReads"));
    await page.route("**/api/v1/now", async (route) => {
      const snapshot: components["schemas"]["Now"] = {
        today: serverTime < midnight ? before : after, due_today: [], still_open: [], any_time: [],
      };
      const headers: Record<string, string> = {};
      if (sendDate) headers.date = new Date(serverTime).toUTCString();
      await route.fulfill({ headers, json: snapshot });
    });

    // The server is controlled by the test, independently of the page's clock.
    const skew = 2 * 60_000;
    await page.clock.install({ time: serverTime + skew });
    await page.goto("/now");
    const oldDate = page.getByText("Wednesday 2 December 2026", { exact: true });
    await expect(oldDate).toBeVisible();
    await clock.freeze(page);
    const initialReads = await browserReads();
    const advanceTo = async (deviceTime: number) => {
      const remaining = deviceTime - await page.evaluate(() => Date.now());
      await page.clock.fastForward(remaining);
    };
    const nextRead = () => page.waitForResponse((response) => new URL(response.url()).pathname === "/api/v1/now", { timeout: 5_000 });

    serverTime = midnight - skew + 1_000;
    if (sendDate) {
      await advanceTo(midnight + 1_000);
      expect(await browserReads()).toBe(initialReads);
    } else {
      const early = nextRead();
      await advanceTo(midnight + 1_000);
      expect((await (await early).json()).today).toBe(before);
      await expect(oldDate).toBeVisible();

      serverTime = midnight - skew + 20_000;
      const stillEarly = nextRead();
      await advanceTo(midnight + 20_000);
      expect((await (await stillEarly).json()).today).toBe(before);
      await expect(oldDate).toBeVisible();
    }

    serverTime = midnight + 10_000;
    const rollover = nextRead();
    await advanceTo(serverTime + skew);
    await page.clock.resume();
    expect((await (await rollover).json()).today).toBe(after);
    await expect(page.getByText("Thursday 3 December 2026", { exact: true })).toBeVisible();
    await clock.freeze(page);
    await advanceTo(midnight + skew + 10 * 60_000);
    expect(await browserReads()).toBe(initialReads + (sendDate ? 1 : 3));
  });
}
