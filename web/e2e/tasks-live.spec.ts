import { createMember, expect, newBrowserContext, signedIn, test } from "./support";
import { addDays, computer, createRoom, createTask, editor, householdToday, leaves, now, openNow, phone, signInAs } from "./tasks";

for (const viewport of [phone, computer]) {
  signedIn.describe(`tasks arrive live at ${viewport.width}px`, () => {
    signedIn.use({ viewport });

    signedIn("every change made in one window arrives in a second window of the household without a reload", async ({ page, context, browser, member }) => {
      const kitchen = await createRoom(context.request, "Kitchen");
      const other = await newBrowserContext(browser, { viewport });
      try {
        const peer = await other.newPage();
        await signInAs(peer, member);
        await openNow(peer);
        await openNow(page);
        const document = await peer.evaluate(() => performance.timeOrigin);

        // created in the editor of one window, in the other at once
        await page.goto("/tasks/new");
        await editor.title(page).fill("Polish the taps");
        await editor.room(page).selectOption({ label: "Kitchen" });
        await editor.add(page).click();
        await expect(page).toHaveURL(/\/now$/);
        await expect(now.row(peer, "Polish the taps")).toContainText("Kitchen");

        // a room renamed on House shows on the task of the other window's Now
        const renamed = await context.request.patch(`/api/v1/rooms/${kitchen.id}`, { data: { name: "Scullery" } });
        expect(renamed.status()).toBe(200);
        await expect(now.row(peer, "Polish the taps")).toContainText("Scullery");
        await expect(now.row(peer, "Polish the taps")).not.toContainText("Kitchen");

        // completed here: it leaves there at once (no row stays over there), and comes back with Undo
        await now.check(page, "Polish the taps").click();
        await expect(now.row(peer, "Polish the taps")).toHaveCount(0);
        await now.undoDone(page, "Polish the taps").click();
        await expect(now.row(peer, "Polish the taps")).toHaveCount(1);

        // discarded here: gone there; nothing is said there about it
        await now.discard(page, "Polish the taps").click();
        await expect(now.row(peer, "Polish the taps")).toHaveCount(0);
        await expect(peer.getByRole("main")).not.toContainText(/discard(ed)?\b.*Polish/i);
        await now.undoDiscard(page, "Polish the taps").click();
        await expect(now.row(peer, "Polish the taps")).toHaveCount(1);

        // edited here: moved there, without a reload
        const created = await (await context.request.get("/api/v1/now")).json() as { due_today: { task_id: string }[] };
        const response = await context.request.put(`/api/v1/tasks/${created.due_today[0].task_id}`, {
          data: { title: "Polish the taps and sink", schedule: { kind: "oneOff", when: { mode: "noDate" } } },
        });
        expect(response.status()).toBe(200);
        await expect(now.section(peer, "Any time").getByRole("link", { name: "Polish the taps and sink" })).toBeVisible();
        await expect(now.section(peer, "Today")).toContainText("Nothing planned for today");

        // a room removed shows on the task at once too, and on House
        const removed = await context.request.delete(`/api/v1/rooms/${kitchen.id}`);
        expect(removed.status()).toBe(204);
        await expect(now.row(peer, "Polish the taps and sink")).not.toContainText("Scullery");

        await peer.getByRole("link", { name: "House", exact: true }).first().click();
        await expect(peer.getByRole("heading", { level: 1, name: "House" })).toBeVisible();
        await expect(peer.getByText("No rooms yet")).toBeVisible();
        await createRoom(context.request, "Attic");
        await expect(peer.getByRole("button", { name: "Move Attic", exact: true })).toBeVisible();

        // it was one document the whole time: nothing reloaded
        expect(await peer.evaluate(() => performance.timeOrigin)).toBe(document);
      } finally {
        await other.close();
      }
    });

    signedIn("what is typed in an open editor is not replaced by a change made elsewhere", async ({ page, context }) => {
      const task = await createTask(context.request, { title: "Wash the windows" });
      await page.goto(`/tasks/${task.id}`);
      await expect(editor.title(page)).toHaveValue("Wash the windows");
      await editor.title(page).fill("Wash the windows, all of them");
      const response = await context.request.put(`/api/v1/tasks/${task.id}`, {
        data: { title: "Changed elsewhere", schedule: { kind: "oneOff", when: { mode: "noDate" } } },
      });
      expect(response.status()).toBe(200);
      await createTask(context.request, { title: "Another one arrives" });
      await expect(editor.title(page)).toHaveValue("Wash the windows, all of them");
      await editor.save(page).click();
      await expect(page).toHaveURL(/\/now$/);
      await expect(now.row(page, "Wash the windows, all of them")).toHaveCount(1);
    });

    signedIn("a task the other window saw leaving is refused quietly when acted on too late", async ({ page, context }) => {
      await createTask(context.request, { title: "Race the clock" });
      await openNow(page);
      const todays = await (await context.request.get("/api/v1/now")).json() as { due_today: { occurrence_id: string }[] };
      // completed from somewhere else a moment before the press
      const done = await context.request.post(`/api/v1/occurrences/${todays.due_today[0].occurrence_id}/complete`);
      expect(done.status()).toBe(204);
      await expect(now.row(page, "Race the clock")).toHaveCount(0);
      // pressing on it now, in a window that has not heard yet, is refused and the list is the truth
      const again = await context.request.post(`/api/v1/occurrences/${todays.due_today[0].occurrence_id}/discard`);
      expect(again.status()).toBe(409);
      await expect(now.section(page, "Today")).toContainText("Nothing planned for today", leaves);
    });
  });
}

test("a second household sees nothing of the first: not its tasks, not its changes, not by their ids", async ({ page, context, browser }) => {
  const first = await createMember(context.request, { name: "Ann" });
  void first;
  const room = await createRoom(context.request, "Private room");
  const task = await createTask(context.request, { title: "Ann's own job", roomId: room.id });
  const today = await householdToday(context.request);
  const later = await createTask(context.request, { title: "Ann's deadline job", when: { mode: "deadline", date: addDays(today, 7) } });

  const otherContext = await newBrowserContext(browser, { viewport: computer });
  try {
    const other = await otherContext.newPage();
    await createMember(otherContext.request, { name: "Ben" });
    await openNow(other);
    await openNow(page);
    await expect(now.row(page, "Ann's own job")).toHaveCount(1);
    await expect(other.getByRole("main")).not.toContainText("Ann");
    await expect(now.section(other, "Today")).toContainText("Nothing planned for today");

    // Ann's changes never reach Ben's open window
    await createTask(context.request, { title: "Ann adds another" });
    await expect(now.row(page, "Ann adds another")).toHaveCount(1);
    const occurrence = ((await (await context.request.get("/api/v1/now")).json()) as { due_today: { occurrence_id: string; task_id: string }[] }).due_today[0];
    await context.request.post(`/api/v1/occurrences/${occurrence.occurrence_id}/complete`);
    await other.waitForTimeout(1500);
    await expect(other.getByRole("main")).not.toContainText("Ann");
    await expect(now.section(other, "Today")).toContainText("Nothing planned for today");
    await expect(other.locator("li[data-row-id]")).toHaveCount(0);

    // Ben's own list is his
    await createTask(otherContext.request, { title: "Ben's own job" });
    await expect(now.row(other, "Ben's own job")).toHaveCount(1);
    await expect(now.row(page, "Ben's own job")).toHaveCount(0);

    // by id: nothing is read, edited, completed, discarded or undone across households
    const reads = await otherContext.request.get(`/api/v1/tasks/${task.id}`);
    expect(reads.status()).toBe(404);
    const edits = await otherContext.request.put(`/api/v1/tasks/${later.id}`, { data: { title: "Hijacked", schedule: { kind: "oneOff", when: { mode: "noDate" } } } });
    expect(edits.status()).toBe(404);
    for (const action of ["complete", "discard", "undo"]) {
      const refused = await otherContext.request.post(`/api/v1/occurrences/${occurrence.occurrence_id}/${action}`);
      expect(refused.status(), action).toBe(404);
    }
    // and another household's room or member cannot be attached to a task
    const stolen = await otherContext.request.post("/api/v1/tasks", { data: { title: "Cross", schedule: { kind: "oneOff", when: { mode: "noDate" } }, room_id: room.id } });
    expect(stolen.status()).toBe(422);
    const assigned = await otherContext.request.post("/api/v1/tasks", { data: { title: "Cross", schedule: { kind: "oneOff", when: { mode: "noDate" } }, assignee_id: first.id } });
    expect(assigned.status()).toBe(422);
  } finally {
    await otherContext.close();
  }
});
