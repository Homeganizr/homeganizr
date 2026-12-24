import { createMember, password } from "../support/api";
import { byId, fill, open, press, scrollTo, signIn } from "../support/app";
import { linkFromMail, uniqueEmail } from "../support/mail";
import { computer, expect, phone, signedIn, sizes, test } from "../support/test";

for (const viewport of sizes) {
  test.describe(`at ${viewport.width}px`, () => {
    test.use({ viewport });

    test("a new household is confirmed by the emailed link", async ({ page }) => {
      const email = uniqueEmail();
      await open(page, "/create");
      await fill(page, "name", "Sam");
      await fill(page, "email", email);
      await fill(page, "password", password);
      await press(page, "button.create");
      await expect(byId(page, "button.new-link").or(byId(page, "link.new-link"))).toBeVisible();

      const { href, secret } = await linkFromMail(email, "/confirm");
      await page.goto(href);
      await expect(byId(page, "button.submit")).toBeVisible();
      await expect(page).toHaveURL("/confirm");
      const kept = await page.evaluate(() =>
        JSON.stringify([location.href, history.state, { ...localStorage }, { ...sessionStorage }]),
      );
      expect(kept.includes(secret), "the secret is kept nowhere").toBe(false);
      await fill(page, "password", password);
      await press(page, "button.submit");
      await expect(page).toHaveURL("/now");
      await expect(byId(page, "heading.page")).toHaveText("Now");
    });

    test("signing in, with a wrong password first, and out again", async ({ page, playwright, baseURL }) => {
      const elsewhere = await playwright.request.newContext({ baseURL });
      const member = await createMember(elsewhere);
      await elsewhere.dispose();
      await open(page, "/signin");
      await signIn(page, { ...member, password: "not the password" });
      await expect(byId(page, "note.signin")).not.toBeEmpty();
      await expect(page).toHaveURL("/signin");

      await fill(page, "password", member.password);
      await press(page, "button.signin");
      await expect(page).toHaveURL("/now");

      if (viewport === phone) {
        // The menu of a phone has no key for it: House does.
        await press(page, "link.nav.house");
        await expect(page).toHaveURL("/house");
        await scrollTo(page, "button.house.sign-out");
        await press(page, "button.house.sign-out");
      } else {
        await press(page, "button.sign-out");
      }
      await expect(page).toHaveURL("/signin");
      await page.goto("/now");
      await expect(byId(page, "button.signin")).toBeVisible();
    });
  });
}

test.describe("links and addresses", () => {
  test.use({ viewport: computer });

  signedIn("a member is invited and joins by the emailed link", async ({ page, member, otherBrowser }) => {
    const email = uniqueEmail();
    await open(page, "/house");
    await fill(page, "member.name", "Robin");
    await fill(page, "member.email", email);
    await fill(page, "member.password", member.password);
    await press(page, "button.member.add");

    const { href, secret } = await linkFromMail(email, "/join");
    const theirs = await otherBrowser();
    await theirs.goto(href);
    await expect(byId(theirs, "button.submit")).toBeVisible();
    expect(theirs.url().includes(secret), "the secret has left the address").toBe(false);
    await fill(theirs, "password", "a password of Robin");
    await press(theirs, "button.submit");
    await expect(theirs).toHaveURL("/now");
    // The owner's window hears of it.
    const members = page.locator('[flt-semantics-identifier^="row.member."]');
    await expect(members).toHaveCount(2);
    await expect(members.last()).toContainText("Robin");
  });

  test("a forgotten password is changed by the emailed link", async ({ page, playwright, baseURL }) => {
    const elsewhere = await playwright.request.newContext({ baseURL });
    const member = await createMember(elsewhere);
    await elsewhere.dispose();
    await open(page, "/signin");
    await press(page, "link.forgot");
    await expect(page).toHaveURL("/forgot-password");
    await fill(page, "email", member.email);
    await press(page, "button.submit");

    const { href, secret } = await linkFromMail(member.email, "/reset-password");
    await page.goto(href);
    await expect(byId(page, "button.submit")).toBeVisible();
    expect(page.url().includes(secret), "the secret has left the address").toBe(false);
    const changed = "another long password";
    await fill(page, "password", changed);
    await press(page, "button.submit");
    await expect(page).toHaveURL("/now");

    await press(page, "button.sign-out");
    await expect(page).toHaveURL("/signin");
    await signIn(page, member);
    await expect(byId(page, "note.signin")).not.toBeEmpty();
    await fill(page, "password", changed);
    await press(page, "button.signin");
    await expect(page).toHaveURL("/now");
  });

  signedIn("an address opened signed out comes back after sign-in", async ({ member, otherBrowser }) => {
    const page = await otherBrowser();
    await page.goto("/things/lists?tab=low");
    await expect(byId(page, "button.signin")).toBeVisible();
    await signIn(page, member);
    await expect(page).toHaveURL("/things/lists?tab=low");
    await expect(byId(page, "section.list")).toBeVisible();
  });

  signedIn("an unknown address says so, and a missing file is a 404", async ({ page }) => {
    const answer = await page.goto("/no/such/screen");
    expect(answer!.status()).toBe(200);
    await expect(byId(page, "link.not-found.now")).toBeVisible();
    await press(page, "link.not-found.now");
    await expect(page).toHaveURL("/now");

    for (const file of ["/missing.js", "/assets/fonts/missing.ttf"]) {
      const response = await page.request.get(file);
      expect(response.status(), file).toBe(404);
    }
  });
});
