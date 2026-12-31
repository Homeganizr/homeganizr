import { byId, fill, open, press, scrollTo, signIn } from "../support/app";
import { demo, startServer } from "../support/server";
import { computer, expect, sizes, test as base } from "../support/test";

const demoOf = (mode: "store" | "public") =>
  base.extend({
    server: async ({}, use) => {
      const server = await startServer(demo.env(mode));
      await use(server);
      await server.stop();
    },
  });

const publicDemo = demoOf("public");
for (const viewport of sizes) {
  publicDemo.describe(`a public demo at ${viewport.width}px`, () => {
    publicDemo.use({ viewport });

    publicDemo("shows its sign-in, and says why the password cannot be changed", async ({ page }) => {
      await open(page, "/signin");
      await expect(byId(page, "note.demo")).toBeVisible();
      await expect(byId(page, "note.demo.sign-in")).toContainText(demo.owner.email);
      await press(page, "button.demo-fill");
      await press(page, "button.signin");
      await expect(page).toHaveURL("/now");
      await expect(byId(page, "note.demo")).toBeVisible();

      await open(page, "/me");
      await scrollTo(page, "note.demo.password");
      await expect(byId(page, "note.demo.password")).not.toBeEmpty();
      await expect(byId(page, "field.password.current")).toHaveCount(0);

      // The server refuses it too, and typed text stays possible.
      const refused = await page.request.put("/api/v1/me/password", { data: {} });
      expect(refused.status()).toBe(403);
      expect((await refused.json()).code).toBe("not_in_public_demo");
      await open(page, "/tasks/new");
      await fill(page, "title", "Written by a visitor");
      await press(page, "button.save");
      await expect(page).not.toHaveURL("/tasks/new");
    });
  });
}

const storeDemo = demoOf("store");
storeDemo.describe("a demo for one visitor", () => {
  storeDemo.use({ viewport: computer });

  storeDemo("a reset brings back what the visitor deleted, and signs them out", async ({ page, server }) => {
    const title = "Water the plants";
    const tasks = async (): Promise<{ id: string; title: string }[]> =>
      (await (await page.request.get("/api/v1/tasks")).json()).running;
    await open(page, "/signin");
    await expect(byId(page, "note.demo.sign-in")).toHaveCount(0);
    await signIn(page, demo.owner);
    await expect(page).toHaveURL("/now");

    const { id } = (await tasks()).find((task) => task.title === title)!;
    expect((await page.request.delete(`/api/v1/tasks/${id}`)).status()).toBe(204);
    await open(page, "/tasks");
    await expect(byId(page, "section.running")).not.toContainText(title);

    await server.restart();
    await page.goto("/tasks");
    await expect(byId(page, "button.signin")).toBeVisible();
    await signIn(page, demo.owner);
    await expect(byId(page, "section.running")).toContainText(title);
  });
});
