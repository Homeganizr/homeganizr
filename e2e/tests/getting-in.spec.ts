import type { Page } from "@playwright/test";
import { password } from "../support/api";
import { byId, fill, open, press, scrollTo, signIn } from "../support/app";
import { linkFromMail, uniqueEmail } from "../support/mail";
import { setupCode } from "../support/server";
import { computer, expect, phone, signedIn, sizes, test } from "../support/test";

/** Everything that the browser keeps of the page: its address, all entries of its history, and its storage. */
const kept = (page: Page) =>
  page.evaluate(() => {
    // TypeScript does not know this part of the browser yet.
    const { navigation } = window as unknown as { navigation: { entries(): { url: string }[] } };
    return JSON.stringify([
      location.href,
      navigation.entries().map(({ url }) => url),
      history.state,
      { ...localStorage },
      { ...sessionStorage },
    ]);
  });

async function expectKeptNowhere(page: Page, secret: string) {
  expect((await kept(page)).includes(secret), "the secret is kept nowhere").toBe(false);
}

for (const viewport of sizes) {
  test.describe(`at ${viewport.width}px`, () => {
    test.use({ viewport });

    test("a new server is set up with its code, once", async ({ page, otherBrowser }) => {
      const owner = { email: uniqueEmail(), password };
      await open(page, "/tasks");
      await expect(page).toHaveURL("/setup");
      await fill(page, "code", "not the setup code");
      await fill(page, "name", "Sam");
      await fill(page, "email", owner.email);
      await fill(page, "password", password);
      await press(page, "button.setup");
      await expect(byId(page, "note.field.code")).not.toBeEmpty();
      await expect(page).toHaveURL("/setup");

      await fill(page, "code", setupCode);
      await press(page, "button.setup");
      await expect(page).toHaveURL("/now");
      await expect(byId(page, "heading.page")).toHaveText("Now");
      await page.goto("/setup");
      await expect(page).toHaveURL("/now");

      const other = await otherBrowser();
      await other.goto("/setup");
      await expect(byId(other, "button.signin")).toBeVisible();
      await expect(other).toHaveURL("/signin");
      await signIn(other, owner);
      await expect(other).toHaveURL("/now");
    });

    signedIn("signing in, with a wrong password first, and out again", async ({ member, otherBrowser }) => {
      const page = await otherBrowser();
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

  test("every address leads to the first run of a new server", async ({ page }) => {
    const addresses = [
      "/",
      "/signin",
      "/things/lists?tab=low",
      "/join#token=abc",
      "/reset-password",
      "/no/such/screen",
    ];
    for (const address of addresses) {
      await page.goto(address);
      await expect(byId(page, "button.setup"), address).toBeVisible();
      await expect(page).toHaveURL("/setup");
    }
  });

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
    await expect(theirs).toHaveURL("/join");
    await expectKeptNowhere(theirs, secret);
    await fill(theirs, "password", "a password of Robin");
    await press(theirs, "button.submit");
    await expect(theirs).toHaveURL("/now");
    // The owner's window hears of it.
    const members = page.locator('[flt-semantics-identifier^="row.member."]');
    await expect(members).toHaveCount(2);
    await expect(members.last()).toContainText("Robin");
  });

  signedIn("a forgotten password is changed by the emailed link", async ({ member, otherBrowser }) => {
    const page = await otherBrowser();
    await open(page, "/signin");
    await press(page, "link.forgot");
    await expect(page).toHaveURL("/forgot-password");
    await fill(page, "email", member.email);
    await press(page, "button.submit");

    const { href, secret } = await linkFromMail(member.email, "/reset-password");
    await page.goto(href);
    await expect(byId(page, "button.submit")).toBeVisible();
    await expect(page).toHaveURL("/reset-password");
    await expectKeptNowhere(page, secret);

    // A second link in the same tab changes the hash only, so the page does not load again.
    const entry = () => page.evaluate(() => history.state?.emailLink as string | undefined);
    const first = await entry();
    expect(first).toBeTruthy();
    const second = "another-link-in-the-same-tab";
    await page.evaluate((token) => {
      location.hash = `token=${token}`;
    }, second);
    await expect.poll(async () => ![undefined, first].includes(await entry()), "an entry of its own").toBe(true);
    await expect(page).toHaveURL("/reset-password");
    await expect(byId(page, "button.submit")).toBeVisible();
    await expectKeptNowhere(page, second);
    await page.goBack();
    await expect.poll(entry, "Back is at the first link").toBe(first);
    await expect(page).toHaveURL("/reset-password");
    await expectKeptNowhere(page, secret);
    // The first link is used now: the server does not know the second one.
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
    // Until the app knows who is signed in, the screen shows without the menu, and the press would be lost.
    await expect(byId(page, "link.nav.now")).toBeVisible();
    await expect(byId(page, "link.not-found.now")).toBeVisible();
    await press(page, "link.not-found.now");
    await expect(page).toHaveURL("/now");

    for (const file of ["/missing.js", "/assets/fonts/missing.ttf"]) {
      const response = await page.request.get(file);
      expect(response.status(), file).toBe(404);
    }
  });
});
