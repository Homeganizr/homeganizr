import { byId, fill, idsFrom, open, press, signIn } from "../support/app";
import { linkFromMail, uniqueEmail } from "../support/mail";
import { computer, expect, phone, signedIn as test, sizes } from "../support/test";

for (const viewport of sizes) {
  test.describe(`at ${viewport.width}px`, () => {
    test.use({ viewport });

    test("the key in the header opens Me, and a new name shows there and on House", async ({ page }) => {
      await open(page, "/now");
      await press(page, "link.me");
      await expect(page).toHaveURL("/me");
      await expect(byId(page, "heading.page")).toHaveText("Me");

      await fill(page, "profile.name", "Maximilienne");
      await press(page, "button.profile.save");
      await expect(byId(page, "link.me")).toHaveAccessibleName("Me, Maximilienne");
      await page.reload();
      await expect(byId(page, "field.profile.name").locator("input")).toHaveValue("Maximilienne");

      await open(page, "/house");
      await expect(page.locator('[flt-semantics-identifier^="row.member."]')).toContainText("Maximilienne");
    });
  });
}

test.describe("on a computer", () => {
  test.use({ viewport: computer });

  test("a new password: this browser stays signed in, another one is signed out, and only the new one works", async ({
    page,
    member,
    otherBrowser,
  }) => {
    const changed = "another long password";
    const other = await otherBrowser();
    await open(other, "/signin");
    await signIn(other, member);
    await expect(other).toHaveURL("/now");

    await open(page, "/me");
    await fill(page, "password.current", "not the password");
    await fill(page, "password.next", changed);
    await press(page, "button.password.save");
    await expect(byId(page, "note.field.password.current")).not.toBeEmpty();
    await fill(page, "password.current", member.password);
    await press(page, "button.password.save");
    await expect(byId(other, "button.signin")).toBeVisible();
    // The page itself did not go, and neither did the session.
    await expect(byId(page, "field.password.current").locator("input")).toHaveValue("");
    await open(page, "/now");
    await expect(page).toHaveURL("/now");

    await signIn(other, member);
    await expect(byId(other, "note.signin")).not.toBeEmpty();
    await fill(other, "password", changed);
    await press(other, "button.signin");
    // It goes back to the screen where the session ended.
    await expect(byId(other, "link.me")).toBeVisible();
  });

  test("a new email counts once its link is confirmed, and the link works once", async ({
    page,
    member,
    otherBrowser,
  }) => {
    const email = uniqueEmail();
    await open(page, "/me");
    await fill(page, "email.new", email);
    await fill(page, "email.password", member.password);
    await press(page, "button.email.send");
    await expect(byId(page, "section.email-waiting")).toContainText(email);

    const { href, secret } = await linkFromMail(email, "/confirm-email");
    // The mailbox can be on another device, where nobody is signed in.
    const mailbox = await otherBrowser();
    await mailbox.goto(href);
    await expect(byId(mailbox, "button.submit")).toBeVisible();
    await expect(mailbox).toHaveURL("/confirm-email");
    expect((await mailbox.evaluate(() => JSON.stringify([location.href, history.state]))).includes(secret)).toBe(false);
    await expect(byId(page, "section.email-waiting")).toBeVisible();
    // The link alone is not enough: the mailbox of a mistyped address is a stranger's.
    await fill(mailbox, "password", "not the password");
    await press(mailbox, "button.submit");
    await expect(byId(mailbox, "note.link")).not.toBeEmpty();
    await fill(mailbox, "password", member.password);
    await press(mailbox, "button.submit");
    await expect(byId(mailbox, "link.way-out")).toBeVisible();
    await expect(byId(mailbox, "button.submit")).toHaveCount(0);
    // The member's window hears of it, and stays signed in.
    await expect(byId(page, "section.email-waiting")).toHaveCount(0);
    await expect(byId(page, "section.email")).toContainText(email);

    await press(mailbox, "link.way-out");
    await expect(mailbox).toHaveURL("/signin");
    await signIn(mailbox, member);
    await expect(byId(mailbox, "note.signin")).not.toBeEmpty();
    await signIn(mailbox, { email, password: member.password });
    await expect(mailbox).toHaveURL("/now");

    const again = await otherBrowser();
    await again.goto(href);
    await fill(again, "password", member.password);
    await press(again, "button.submit");
    await expect(byId(again, "button.submit")).toHaveCount(0);
    await expect(byId(again, "link.way-out")).toBeVisible();
  });
});

test.describe("on a phone", () => {
  test.use({ viewport: phone });

  test("House has the household's panels only, and an old address of the others leads to Me", async ({ page }) => {
    // Tall enough for the whole screen: only what is on it or near it has a name.
    await page.setViewportSize({ width: phone.width, height: 4000 });
    await open(page, "/house");
    await expect(byId(page, "section.household")).toBeVisible();
    const panels = async () => (await idsFrom(page, "section.")).filter((id) => /^[a-z-]+$/.test(id));
    expect(await panels()).toEqual(expect.arrayContaining(["members", "household"]));
    const moved = ["language", "time-format", "agents", "devices", "notifications", "profile", "email", "password"];
    expect((await panels()).filter((id) => moved.includes(id))).toEqual([]);

    await page.setViewportSize(phone);
    await page.goto("/house#devices");
    await expect(page).toHaveURL("/me#devices");
    await expect(byId(page, "section.devices")).toBeInViewport();
  });
});
