import { expect, signedIn } from "./support";
import { computer, createTask, editor, leaves, now, openNow, phone, writes } from "./tasks";

/**
 * One press, one request (the architecture's rule for the frontend's data): a real double click on a key, the second
 * click arriving before the screen has been drawn again, sends one request.
 */
for (const viewport of [phone, computer]) {
  signedIn.describe(`one press, one request at ${viewport.width}px`, () => {
    signedIn.use({ viewport });

    signedIn("a double click on the check completes once", async ({ page, context }) => {
      await createTask(context.request, { title: "Papa check" });
      await createTask(context.request, { title: "Quebec companion" });
      await openNow(page);
      const sent = writes(page);
      await now.check(page, "Papa check").dblclick();
      await expect(now.undoDone(page, "Papa check")).toBeVisible();
      // let any second request show up
      await page.waitForTimeout(800);
      expect(sent.calls).toEqual(["POST /api/v1/occurrences/:id/complete"]);
      await expect(now.undoDone(page, "Papa check")).toBeVisible();
    });

    signedIn("a double click on Discard sends one discard", async ({ page, context }) => {
      await createTask(context.request, { title: "Romeo discard" });
      await openNow(page);
      const sent = writes(page);
      await now.discard(page, "Romeo discard").dblclick();
      await page.waitForTimeout(800);
      expect(sent.calls.filter((call) => call.endsWith("/discard"))).toEqual(["POST /api/v1/occurrences/:id/discard"]);
    });

    // The Undo key takes the Discard key's place under the pointer: the second click must not land on it.
    signedIn("a double click on Discard leaves the task discarded, with its Undo key still offered", async ({ page, context }) => {
      await createTask(context.request, { title: "Sierra discard kept" });
      await openNow(page);
      const sent = writes(page);
      await now.discard(page, "Sierra discard kept").dblclick();
      await page.waitForTimeout(800);
      expect(sent.calls).toEqual(["POST /api/v1/occurrences/:id/discard"]);
      await expect(now.undoDiscard(page, "Sierra discard kept")).toBeVisible();
    });

    signedIn("a double click on Undo undoes once", async ({ page, context }) => {
      await createTask(context.request, { title: "Tango undo" });
      await openNow(page);
      await now.check(page, "Tango undo").click();
      await expect(now.undoDone(page, "Tango undo")).toBeVisible();
      const sent = writes(page);
      await now.undoDone(page, "Tango undo").dblclick();
      await page.waitForTimeout(800);
      expect(sent.calls).toEqual(["POST /api/v1/occurrences/:id/undo"]);
      await expect(now.row(page, "Tango undo")).toHaveCount(1);
      await expect(now.check(page, "Tango undo")).not.toBeChecked();
      // and what the server holds is the task, open
      await page.reload();
      await expect(now.row(page, "Tango undo")).toHaveCount(1);
    });

    signedIn("a double click on Undo after a discard undoes once", async ({ page, context }) => {
      await createTask(context.request, { title: "Uniform undo" });
      await openNow(page);
      await now.discard(page, "Uniform undo").click();
      await expect(now.undoDiscard(page, "Uniform undo")).toBeVisible();
      const sent = writes(page);
      await now.undoDiscard(page, "Uniform undo").dblclick();
      await page.waitForTimeout(800);
      expect(sent.calls).toEqual(["POST /api/v1/occurrences/:id/undo"]);
      await expect(now.row(page, "Uniform undo")).toHaveCount(1);
    });

    signedIn("a double click on the save key, and Enter pressed twice, send one save each", async ({ page, context }) => {
      await page.goto("/tasks/new");
      await editor.title(page).fill("Victor new");
      const sent = writes(page);
      await editor.add(page).dblclick();
      await expect(page).toHaveURL(/\/now$/);
      await page.waitForTimeout(500);
      expect(sent.calls).toEqual(["POST /api/v1/tasks"]);
      await expect(now.row(page, "Victor new")).toHaveCount(1);

      // editing: Enter pressed twice in a field
      await now.title(page, "Victor new").click();
      await editor.title(page).fill("Victor new edited");
      sent.clear();
      await editor.title(page).press("Enter");
      await editor.title(page).press("Enter").catch(() => undefined);
      await expect(page).toHaveURL(/\/now$/);
      await page.waitForTimeout(500);
      expect(sent.calls).toEqual(["PUT /api/v1/tasks/:id"]);

      // and a double click on the save key of an edit
      await now.title(page, "Victor new edited").click();
      await editor.title(page).fill("Victor new edited twice");
      sent.clear();
      await editor.save(page).dblclick();
      await expect(page).toHaveURL(/\/now$/);
      await page.waitForTimeout(500);
      expect(sent.calls).toEqual(["PUT /api/v1/tasks/:id"]);
      await expect(now.row(page, "Victor new edited twice")).toHaveCount(1);
      expect(context).toBeTruthy();
    });

    signedIn("a press on a key still busy with an earlier request does nothing more", async ({ page, context }) => {
      await createTask(context.request, { title: "Whiskey slow" });
      await openNow(page);
      // hold the first answer back, press again meanwhile, then let it through
      let release: () => void = () => undefined;
      const held = new Promise<void>((resolve) => (release = resolve));
      await page.route("**/api/v1/occurrences/*/complete", async (route) => {
        await held;
        await route.continue();
      });
      const sent = writes(page);
      await now.check(page, "Whiskey slow").click();
      await expect(now.undoDone(page, "Whiskey slow")).toBeVisible();
      await now.check(page, "Whiskey slow").click({ force: true }).catch(() => undefined);
      await page.waitForTimeout(300);
      release();
      await expect(now.row(page, "Whiskey slow")).toHaveCount(0, leaves);
      expect(sent.calls.filter((call) => call.endsWith("/complete"))).toEqual(["POST /api/v1/occurrences/:id/complete"]);
    });
  });
}
