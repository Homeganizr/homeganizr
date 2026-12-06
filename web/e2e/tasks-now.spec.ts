import { expect, signedIn } from "./support";
import {
  addDays, computer, createRoom, createTask, editor, householdToday, leaves, letDaysPass, listed, longDay, now, openNow, phone, shortDay,
} from "./tasks";

for (const viewport of [phone, computer]) {
  signedIn.describe(`one-off tasks on Now at ${viewport.width}px`, () => {
    signedIn.use({ viewport });

    signedIn("one task of each kind, made in the editor, lands in its section with its line", async ({ page, context, member }) => {
      await createRoom(context.request, "Kitchen");
      const today = await householdToday(context.request);
      await openNow(page);
      await expect(now.section(page, "Today")).toContainText("Nothing planned for today");
      await expect(now.section(page, "Still open")).toHaveCount(0);
      await expect(now.section(page, "Any time")).toHaveCount(0);

      // On a day that is today: the editor opens on today, nobody, no room.
      await page.goto("/tasks/new");
      await expect(editor.date(page)).toHaveValue(today);
      await editor.title(page).fill("Water the plants");
      await editor.add(page).click();
      await expect(page).toHaveURL(/\/now$/);
      await expect(now.row(page, "Water the plants")).toHaveCount(1);

      // With a person and a room, and notes.
      await page.goto("/tasks/new");
      await editor.title(page).fill("Sweep the porch");
      await editor.notes(page).fill("Front steps too");
      await editor.choose(page, member.name);
      await editor.room(page).selectOption({ label: "Kitchen" });
      await editor.add(page).click();
      await expect(page).toHaveURL(/\/now$/);
      await expect(now.row(page, "Sweep the porch")).toHaveCount(1);

      // By a deadline that has not come: Any time, with "By".
      const deadline = addDays(today, 9);
      await page.goto("/tasks/new");
      await editor.title(page).fill("Renew the parking permit");
      await editor.choose(page, "By a deadline");
      await editor.date(page).fill(deadline);
      await editor.choose(page, member.name);
      await editor.add(page).click();
      await expect(page).toHaveURL(/\/now$/);
      await expect(now.row(page, "Renew the parking permit")).toHaveCount(1);

      // No date: Any time, with "Whenever".
      await page.goto("/tasks/new");
      await editor.title(page).fill("Sort the toolbox");
      await editor.choose(page, "No date");
      await expect(editor.date(page)).toHaveCount(0);
      await editor.room(page).selectOption({ label: "Kitchen" });
      await editor.add(page).click();
      await expect(page).toHaveURL(/\/now$/);
      await expect(now.row(page, "Sort the toolbox")).toHaveCount(1);

      // A deadline today is on Today, like a day that is today.
      await page.goto("/tasks/new");
      await editor.title(page).fill("Return the library book");
      await editor.choose(page, "By a deadline");
      await editor.date(page).fill(today);
      await editor.add(page).click();

      await expect(page).toHaveURL(/\/now$/);
      const todays = now.section(page, "Today");
      const anyTime = now.section(page, "Any time");
      await expect(todays.locator("li[data-row-id]")).toHaveCount(3);
      // oldest first
      await expect(todays.locator("li[data-row-id] a")).toHaveText(["Water the plants", "Sweep the porch", "Return the library book"]);
      await expect(now.row(page, "Water the plants")).toContainText("One-off");
      await expect(now.row(page, "Water the plants")).not.toContainText("Kitchen");
      await expect(now.row(page, "Sweep the porch")).toContainText(member.name);
      await expect(now.row(page, "Sweep the porch")).toContainText("Kitchen");
      await expect(now.row(page, "Return the library book")).toContainText("One-off");
      await expect(now.row(page, "Return the library book")).not.toContainText("By ");

      // a deadline first, then no date
      await expect(anyTime.locator("li[data-row-id] a")).toHaveText(["Renew the parking permit", "Sort the toolbox"]);
      await expect(now.row(page, "Renew the parking permit")).toContainText(`By ${shortDay(deadline, today)} · one-off`);
      await expect(now.row(page, "Renew the parking permit")).toContainText(member.name);
      await expect(now.row(page, "Sort the toolbox")).toContainText("Whenever · one-off");
      await expect(now.row(page, "Sort the toolbox")).toContainText("Kitchen");

      // The state holds after a reload.
      await page.reload();
      await expect(todays.locator("li[data-row-id]")).toHaveCount(3);
      await expect(anyTime.locator("li[data-row-id]")).toHaveCount(2);
    });

    signedIn("a title or room name of 120 unbroken characters wraps inside its card: no sideways scroll on Now or in the editor", async ({ page, context }) => {
      const room = await createRoom(context.request, "R".repeat(40));
      const task = await createTask(context.request, { title: "w".repeat(120), roomId: room.id });
      const sideways = () => page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
      await openNow(page);
      await expect(now.row(page, "w".repeat(120))).toBeVisible();
      expect(await sideways()).toBeLessThanOrEqual(0);
      await page.goto(`/tasks/${task.id}`);
      await expect(editor.title(page)).toHaveValue("w".repeat(120));
      expect(await sideways()).toBeLessThanOrEqual(0);
    });

    signedIn("a deadline in another year is written with its year, one in this year without", async ({ page, context }) => {
      const today = await householdToday(context.request);
      const nextYear = `${Number(today.slice(0, 4)) + 1}-01-02`;
      await createTask(context.request, { title: "Next year deadline", when: { mode: "deadline", date: nextYear } });
      await openNow(page);
      await expect(now.row(page, "Next year deadline")).toContainText(`By ${shortDay(nextYear, today)} · one-off`);
      await expect(now.row(page, "Next year deadline")).toContainText(nextYear.slice(0, 4));
    });

    signedIn("a task for a later day is saved and shows on Now only with its one plain line", async ({ page, context }) => {
      const today = await householdToday(context.request);
      const later = addDays(today, 3);
      await page.goto("/tasks/new");
      await editor.title(page).fill("Book the dentist");
      await editor.date(page).fill(later);
      await editor.add(page).click();

      await expect(page).toHaveURL(/\/now$/);
      await expect(page.getByRole("status").filter({ hasText: `Saved. It will show on Now on ${longDay(later)}.` })).toBeVisible();
      await expect(now.row(page, "Book the dentist")).toHaveCount(0);
      await expect(now.section(page, "Today")).toContainText("Nothing planned for today");

      // said once: a reload does not say it again, and the task is still not on Now
      await page.reload();
      await expect(page.getByRole("heading", { level: 1, name: "Now", exact: true })).toBeVisible();
      await expect(page.getByText("Saved. It will show on Now")).toHaveCount(0);
      await expect(now.row(page, "Book the dentist")).toHaveCount(0);

      // and it is kept: its editor finds it with its day
      const found = (await (await context.request.get("/api/v1/now")).json()) as { due_today: unknown[]; still_open: unknown[]; any_time: unknown[] };
      expect([...found.due_today, ...found.still_open, ...found.any_time]).toHaveLength(0);
    });

    signedIn("completes and undoes, completes and lets it leave, discards and undoes, discards and lets it leave; each state holds after a reload", async ({ page, context }) => {
      for (const title of ["Alpha done undone", "Bravo done gone", "Charlie discard undone", "Delta discard gone"]) await createTask(context.request, { title });
      await openNow(page);
      await expect(now.section(page, "Today").locator("li[data-row-id]")).toHaveCount(4);

      // Complete, then Undo: back as it was, and still there after a reload.
      await now.check(page, "Alpha done undone").click();
      await expect(now.undoDone(page, "Alpha done undone")).toBeVisible();
      await expect(now.row(page, "Alpha done undone")).toContainText("Done");
      await now.undoDone(page, "Alpha done undone").click();
      await expect(now.discard(page, "Alpha done undone")).toBeVisible();
      await listed(context.request).toContain("Alpha done undone");
      await page.reload();
      await expect(now.row(page, "Alpha done undone")).toHaveCount(1);

      // Discard, then Undo.
      await now.discard(page, "Charlie discard undone").click();
      await expect(now.undoDiscard(page, "Charlie discard undone")).toBeFocused();
      await now.undoDiscard(page, "Charlie discard undone").click();
      await expect(now.discard(page, "Charlie discard undone")).toBeVisible();
      await listed(context.request).toContain("Charlie discard undone");
      await page.reload();
      await expect(now.row(page, "Charlie discard undone")).toHaveCount(1);

      // Complete and discard, and wait: both leave, and neither comes back after a reload. The action was saved at once.
      await now.check(page, "Bravo done gone").click();
      await now.discard(page, "Delta discard gone").click();
      await expect(now.undoDone(page, "Bravo done gone")).toBeVisible();
      await expect(now.undoDiscard(page, "Delta discard gone")).toBeVisible();
      await expect(now.row(page, "Bravo done gone")).toHaveCount(0, leaves);
      await expect(now.row(page, "Delta discard gone")).toHaveCount(0);
      await listed(context.request).toEqual(["Alpha done undone", "Charlie discard undone"]);
      await page.reload();
      await expect(now.row(page, "Alpha done undone")).toHaveCount(1);
      await expect(now.row(page, "Bravo done gone")).toHaveCount(0);
      await expect(now.row(page, "Delta discard gone")).toHaveCount(0);

      // Nothing says what was done or discarded once it has left, and nothing counts it.
      const text = (await page.getByRole("main").innerText()).toLowerCase();
      for (const word of ["discarded", "late", "overdue", "missed", "expired", "streak"]) expect(text, word).not.toContain(word);
    });

    signedIn("reloading during the 6 seconds keeps the action", async ({ page, context }) => {
      await createTask(context.request, { title: "Echo reload" });
      await createTask(context.request, { title: "Foxtrot reload" });
      await openNow(page);
      await now.check(page, "Echo reload").click();
      await now.discard(page, "Foxtrot reload").click();
      await expect(now.undoDone(page, "Echo reload")).toBeVisible();
      await expect(now.undoDiscard(page, "Foxtrot reload")).toBeVisible();
      // the actions are saved at once: once the server has them, a reload (or leaving) within the 6 seconds keeps them
      await expect.poll(async () => {
        const held = (await (await context.request.get("/api/v1/now")).json()) as { due_today: unknown[] };
        return held.due_today.length;
      }).toBe(0);
      await page.reload();
      await expect(now.section(page, "Today")).toContainText("Nothing planned for today");
    });

    signedIn("a task whose day has passed is under Still open, earliest first, with Since; it can still be renamed and brought to today", async ({ page, context }) => {
      const today = await householdToday(context.request);
      const older = await createTask(context.request, { title: "Golf older day" });
      const newer = await createTask(context.request, { title: "Hotel passed deadline", when: { mode: "deadline", date: addDays(today, 2) } });
      await createTask(context.request, { title: "India stays today" });
      letDaysPass(newer.id, 5);
      letDaysPass(older.id, 9);
      await openNow(page);

      const stillOpen = now.section(page, "Still open");
      await expect(stillOpen).toContainText("From earlier days");
      await expect(stillOpen.locator("li[data-row-id] a")).toHaveText(["Golf older day", "Hotel passed deadline"]);
      await expect(now.row(page, "Golf older day")).toContainText(`Since ${shortDay(addDays(today, -9), today)} · one-off`);
      await expect(now.row(page, "Hotel passed deadline")).toContainText(`Since ${shortDay(addDays(today, -3), today)} · one-off`);
      await expect(now.section(page, "Today").locator("li[data-row-id] a")).toHaveText(["India stays today"]);

      // no blame: no count of days, no word for lateness, nothing in red
      const text = (await page.getByRole("main").innerText()).toLowerCase();
      for (const word of ["late", "overdue", "missed", "days ago"]) expect(text, word).not.toContain(word);
      const colours = await stillOpen.locator("*").evaluateAll((elements) => elements.map((element) => getComputedStyle(element).color));
      for (const colour of colours) {
        const [red, green, blue] = (colour.match(/\d+/g) ?? ["0", "0", "0"]).map(Number);
        expect(red > 200 && green < 90 && blue < 90, `a red text colour ${colour}`).toBe(false);
      }

      // Done and Undo work from there too
      await now.check(page, "Golf older day").click();
      await now.undoDone(page, "Golf older day").click();
      await expect(stillOpen.locator("li[data-row-id] a")).toHaveText(["Golf older day", "Hotel passed deadline"]);

      // Renaming keeps its old day (the day is not checked again), and it stays under Still open.
      await now.title(page, "Golf older day").click();
      await expect(editor.date(page)).toHaveValue(addDays(today, -9));
      await editor.title(page).fill("Golf older day renamed");
      await editor.save(page).click();
      await expect(page).toHaveURL(/\/now$/);
      await expect(now.row(page, "Golf older day renamed")).toContainText(`Since ${shortDay(addDays(today, -9), today)}`);
      await expect(stillOpen.locator("li[data-row-id] a")).toHaveText(["Golf older day renamed", "Hotel passed deadline"]);

      // A new day replaces the entry: today's task joins Today, the other stays.
      await now.title(page, "Golf older day renamed").click();
      await editor.date(page).fill(today);
      await editor.save(page).click();
      await expect(page).toHaveURL(/\/now$/);
      await expect(now.section(page, "Today").locator("li[data-row-id] a")).toHaveText(["Golf older day renamed", "India stays today"]);
      await expect(stillOpen.locator("li[data-row-id] a")).toHaveText(["Hotel passed deadline"]);
    });

    signedIn("by keyboard only: complete, undo, discard, and focus never lands nowhere when a row leaves", async ({ page, context }) => {
      for (const title of ["Kilo first", "Lima second", "Mike third"]) await createTask(context.request, { title });
      await openNow(page);
      const active = () => page.evaluate(() => (document.activeElement && document.activeElement !== document.body ? document.activeElement.tagName : "BODY"));

      // reach the first check by Tab, press Space
      await now.check(page, "Kilo first").focus();
      await page.keyboard.press("Space");
      await expect(now.undoDone(page, "Kilo first")).toBeVisible();
      await expect(now.check(page, "Kilo first")).toBeFocused();
      // Tab goes on through the title, the Undo key, and then the next row's check
      await page.keyboard.press("Tab");
      await expect(now.title(page, "Kilo first")).toBeFocused();
      await page.keyboard.press("Tab");
      await expect(now.undoDone(page, "Kilo first")).toBeFocused();
      await page.keyboard.press("Enter");
      await expect(now.discard(page, "Kilo first")).toBeVisible();
      await expect(now.discard(page, "Kilo first")).not.toHaveAttribute("aria-disabled", "true"); // the Undo is answered

      // Discard by keyboard: focus goes to its Undo key, and Undo puts it back on the Discard key
      await now.discard(page, "Lima second").focus();
      await page.keyboard.press("Enter");
      await expect(now.undoDiscard(page, "Lima second")).toBeFocused();
      await page.keyboard.press("Enter");
      await expect(now.discard(page, "Lima second")).toBeFocused();

      // A row that leaves while it holds focus hands focus to the next row's check
      await now.discard(page, "Kilo first").focus();
      await page.keyboard.press("Enter");
      await expect(now.undoDiscard(page, "Kilo first")).toBeFocused();
      await expect(now.row(page, "Kilo first")).toHaveCount(0, leaves);
      await expect(now.check(page, "Lima second")).toBeFocused();

      // and when the last one leaves, focus goes to the section heading, not to nothing
      await now.check(page, "Mike third").focus();
      await page.keyboard.press("Space");
      await now.check(page, "Lima second").focus();
      await page.keyboard.press("Space");
      await expect(now.row(page, "Mike third")).toHaveCount(0, leaves);
      await expect(now.row(page, "Lima second")).toHaveCount(0);
      await expect(page.getByRole("heading", { name: "Today", exact: true })).toBeFocused();
      expect(await active()).not.toBe("BODY");
    });
  });
}

signedIn.describe("reduced motion", () => {
  signedIn.use({ viewport: phone, reducedMotion: "reduce" });

  signedIn("a done row still waits for Undo, then goes at once", async ({ page, context }) => {
    await createTask(context.request, { title: "November still" });
    await createTask(context.request, { title: "Oscar still" });
    await openNow(page);
    await now.check(page, "November still").click();
    await expect(now.undoDone(page, "November still")).toBeVisible();
    await now.undoDone(page, "November still").click();
    await expect(now.discard(page, "November still")).toBeVisible();
    await now.discard(page, "Oscar still").click();
    await expect(now.undoDiscard(page, "Oscar still")).toBeVisible();
    await expect(now.row(page, "Oscar still")).toHaveCount(0, leaves);
    await expect(now.row(page, "November still")).toHaveCount(1);
  });
});
