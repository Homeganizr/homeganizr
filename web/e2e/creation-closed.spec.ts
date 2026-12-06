import { expect, note, open, signupEndpoint, test, uniqueEmail, words } from "./support";

// The operator can close household creation. A second backend is started with it closed (see playwright.config.ts) and
// these specs send the screens' requests to it, so what the person sees is what that server says.
const closed = `http://127.0.0.1:${process.env.E2E_CLOSED_BACKEND_PORT}`;

test.describe("household creation closed by the operator", () => {
  test.use({ viewport: { width: 375, height: 812 } });

  test.beforeEach(async ({ page }) => {
    await page.route("**/api/v1/**", async (route) => {
      const url = new URL(route.request().url());
      const response = await route.fetch({ url: `${closed}${url.pathname}${url.search}` });
      await route.fulfill({ response });
    });
  });

  test("the sign-in screen does not offer it, and /create goes to sign-in", async ({ page }) => {
    // The offer would appear after the server's answer, and "closed" looks the same as "not answered yet". /create leaves
    // for the sign-in screen only once the app holds the answer "closed", and the sign-in screen it lands on is drawn from
    // that same answer: so the offer is checked there, after that move.
    await page.goto("/create");
    await expect(page).toHaveURL(/\/signin$/);
    await expect(page.getByRole("heading", { level: 1, name: words("en", "screens.signIn.welcome") })).toBeVisible();
    // let the screen draw what it holds before asserting an absence
    await page.evaluate(() => new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(done))));
    await expect(page.getByRole("link", { name: words("en", "screens.signIn.startLink") })).toHaveCount(0);
    await expect(page.getByText(words("en", "screens.signIn.startPrompt"))).toHaveCount(0);
  });

  test("the server refuses it with a plain sentence", async ({ request }) => {
    const response = await request.post(`${closed}${signupEndpoint}`, {
      data: { name: "Sam", email: uniqueEmail("closed"), password: "correct horse battery", time_zone: "UTC" },
    });
    expect(response.status()).toBe(403);
    expect(await response.json()).toMatchObject({ code: "household_creation_closed" });
  });
});

test.describe("household creation open", () => {
  test("the sign-in screen offers it", async ({ page }) => {
    await open(page, "/signin", words("en", "screens.signIn.welcome"));
    await expect(page.getByRole("link", { name: words("en", "screens.signIn.startLink") })).toBeVisible();
    await expect(note(page)).toHaveCount(0);
  });
});
