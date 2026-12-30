import { joinHousehold } from "../support/api";
import { byId, fill, open, press, scrollTo, signIn } from "../support/app";
import { mailArrives } from "../support/mail";
import { computer, expect, phone, signedIn as test, sizes } from "../support/test";

for (const viewport of sizes) {
  test.describe(`at ${viewport.width}px`, () => {
    test.use({ viewport });

    test("a member deletes their account: every device is signed out, and the household goes on", async ({
      page,
      otherBrowser,
    }) => {
      const theirs = await otherBrowser();
      const noor = await joinHousehold(page.request, theirs.request, "Noor");
      const second = await otherBrowser();
      await open(second, "/signin");
      await signIn(second, noor);
      await expect(second).toHaveURL("/now");
      await open(page, "/house");
      await expect(page.locator('[flt-semantics-identifier^="row.member."]')).toHaveCount(2);

      await open(theirs, "/me");
      await scrollTo(theirs, "button.delete-account");
      await fill(theirs, "delete-account.password", "not the password");
      await press(theirs, "button.delete-account");
      await expect(byId(theirs, "note.field.delete-account.password")).not.toBeEmpty();
      await fill(theirs, "delete-account.password", noor.password);
      await press(theirs, "button.delete-account");

      await expect(byId(theirs, "note.opening")).toContainText("Your account is deleted.");
      await expect(byId(second, "button.signin")).toBeVisible();
      await expect(page.locator('[flt-semantics-identifier^="row.member."]')).toHaveCount(1);
      await signIn(theirs, noor);
      await expect(byId(theirs, "note.signin")).not.toBeEmpty();
      await mailArrives(noor.email, "Your Homeganizr account was deleted");
    });
  });
}

test.describe("on a computer", () => {
  test.use({ viewport: computer });

  test("the owner hands the household over, then deletes their account", async ({ page, member, otherBrowser }) => {
    const theirs = await otherBrowser();
    const noor = await joinHousehold(page.request, theirs.request, "Noor");
    await open(theirs, "/house");
    await expect(byId(theirs, "field.member.name")).toHaveCount(0);

    await open(page, "/me");
    await scrollTo(page, "link.delete-account.house");
    await expect(byId(page, "button.delete-account")).toHaveCount(0);
    await press(page, "link.delete-account.house");
    await expect(page).toHaveURL("/house");
    const key = page.locator('[flt-semantics-identifier^="button.member.make-owner."]');
    await expect(key).toHaveCount(1);
    await press(page, (await key.getAttribute("flt-semantics-identifier"))!);
    await fill(page, "member.make-owner.password", member.password);
    await press(page, "button.member.make-owner.confirm");

    // Both windows learn it: the keys of the owner change hands.
    await expect(byId(theirs, "field.member.name")).toBeVisible();
    await expect(byId(theirs, `button.member.remove.${member.id}`)).toBeVisible();
    await expect(byId(page, "field.member.name")).toHaveCount(0);
    await expect(key).toHaveCount(0);

    await open(page, "/me");
    await scrollTo(page, "button.delete-account");
    await fill(page, "delete-account.password", member.password);
    await press(page, "button.delete-account");
    await expect(byId(page, "note.opening")).toContainText("Your account is deleted.");
    await expect(theirs.locator('[flt-semantics-identifier^="row.member."]')).toHaveCount(1);
    await mailArrives(noor.email, "You're now the owner of your Homeganizr household");
    await mailArrives(member.email, "Your Homeganizr account was deleted");
  });
});

test.describe("on a phone", () => {
  test.use({ viewport: phone });

  test("the last member cannot delete their account", async ({ page, member }) => {
    await open(page, "/me");
    await scrollTo(page, "section.delete-account");
    await expect(byId(page, "section.delete-account")).toContainText("You are the only member of this household");
    await expect(byId(page, "button.delete-account")).toHaveCount(0);
    const answer = await page.request.post("/api/v1/me/deletion", { data: { password: member.password } });
    expect(answer.status()).toBe(409);
    expect(await answer.json()).toMatchObject({ code: "last_member" });
    await open(page, "/now");
    await expect(page).toHaveURL("/now");
  });
});
