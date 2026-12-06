import { createMember, expect, open, test, words } from "./support";

test.describe("a release build", () => {
  const baseURL = `http://localhost:${process.env.E2E_RELEASE_WEB_PORT}`;
  test.use({ baseURL });

  test("shows a refresh note across navigation and reloads only on request", async ({ page, context }) => {
    await createMember(context.request);
    await open(page, "/now", "Now");
    const note = page.getByRole("status").filter({ hasText: words("en", "newVersion.text") });
    await expect(note).toBeVisible();

    const navigations: string[] = [];
    page.on("request", (request) => {
      if (request.isNavigationRequest() && request.frame() === page.mainFrame()) navigations.push(request.url());
    });
    await page.getByRole("link", { name: "Upcoming", exact: true }).click();
    await expect(page.getByRole("heading", { level: 1, name: "Upcoming" })).toBeVisible();
    await expect(note).toBeVisible();
    expect(navigations).toEqual([]);

    const refresh = note.getByRole("button", { name: words("en", "newVersion.refresh") });
    await refresh.focus();
    await Promise.all([page.waitForEvent("domcontentloaded"), refresh.press("Enter")]);
    await expect(page.getByRole("heading", { level: 1, name: "Upcoming" })).toBeVisible();
    await expect(note).toBeVisible(); // This fixture still serves the older bundle after the refresh.
    expect(navigations).toEqual([baseURL + "/upcoming"]);
  });
});

test("the development shell stays quiet with a release backend", async ({ page, context }) => {
  await createMember(context.request);
  const socket = page.waitForEvent("websocket", { predicate: (ws) => new URL(ws.url()).pathname === "/api/v1/live" });
  const greeting = socket.then((ws) => ws.waitForEvent("framereceived"));
  await open(page, "/now", "Now");
  expect(JSON.parse((await greeting).payload.toString())).toMatchObject({ type: "hello", version: "v1.1.0" });
  await expect(page.getByText(words("en", "newVersion.text"), { exact: true })).toHaveCount(0);
});
