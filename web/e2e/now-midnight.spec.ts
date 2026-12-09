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
      await expect(anyTime).toHaveCount(0);
      expect(reads).toBe(2);
    });
  });
}
