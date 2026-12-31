import type { Page } from "@playwright/test";
import { joinHousehold, turnOnTwoStep } from "../support/api";
import { byId, expectKeptNowhere, fill, open, press, scrollTo, signIn } from "../support/app";
import { authenticator } from "../support/codes";
import { linkFromMail } from "../support/mail";
import { computer, expect, signedIn as test, sizes } from "../support/test";

/** Types a code and sends it. */
async function enterCode(page: Page, code: string) {
  await fill(page, "code", code);
  await press(page, "button.second-step");
}

for (const viewport of sizes) {
  test.describe(`at ${viewport.width}px`, () => {
    test.use({ viewport });

    test("it is turned on from Me, and signing in then takes a code", async ({ page, member, otherBrowser }) => {
      await open(page, "/me");
      await scrollTo(page, "button.two-step.on");
      await fill(page, "two-step.password", member.password);
      await press(page, "button.two-step.on");
      await expect(byId(page, "image.two-step")).toBeVisible();
      // The input over a field has the field's text once the field has had the focus.
      await press(page, "field.two-step.key");
      const key = byId(page, "field.two-step.key").locator("input, textarea");
      // Compared here: a failed assertion must not print the key.
      await expect
        .poll(async () => /^([A-Z2-7]{4} ?)+$/.test(await key.inputValue()), "the key can be read")
        .toBe(true);
      const app = authenticator(await key.inputValue());
      await fill(page, "two-step.code", await app());
      await press(page, "button.two-step.confirm");
      await expect(byId(page, "section.two-step-codes")).toBeVisible();
      // All of them are in view, without a turn of the wheel.
      await expect(byId(page, "text.two-step.code.10")).toBeInViewport({ ratio: 1 });
      const recovery = await byId(page, "text.two-step.code.1").textContent();
      await press(page, "button.two-step.codes.done");
      await expect(byId(page, "button.two-step.turn-off")).toBeVisible();
      await expect(byId(page, "section.two-step-codes")).toHaveCount(0);
      await expectKeptNowhere(page, recovery!.trim());

      const other = await otherBrowser();
      await open(other, "/signin");
      const asked = other.waitForResponse("**/api/v1/session");
      await signIn(other, member);
      const answer = await asked;
      expect(answer.status()).toBe(202);
      await expect(byId(other, "button.second-step")).toBeVisible();
      await expect(other).toHaveURL("/signin");
      await expectKeptNowhere(other, (await answer.json()).proof);
      await enterCode(other, "000000");
      await expect(byId(other, "note.second-step")).not.toBeEmpty();
      await expect(byId(other, "field.code").locator("input")).toHaveValue("");
      await enterCode(other, await app());
      await expect(other).toHaveURL("/now");
      await expect(byId(other, "heading.page")).toHaveText("Now");
    });

    test("the owner turns it off for a member, who then signs in with the password alone", async ({
      page,
      member,
      otherBrowser,
    }) => {
      const theirs = await otherBrowser();
      const robin = await joinHousehold(page.request, theirs.request, "Robin");
      await open(page, "/house");
      const row = page.locator('[flt-semantics-identifier^="row.member."]').last();
      const off = page.locator('[flt-semantics-identifier^="button.member.two-step."]');
      await scrollTo(page, "button.member.add");
      await expect(row).toContainText("Robin");
      await expect(off).toHaveCount(0);
      // The owner's window hears of it.
      await turnOnTwoStep(theirs.request, robin.password);
      await expect(off).toHaveCount(1);
      await press(page, (await off.getAttribute("flt-semantics-identifier"))!);
      await fill(page, "member.two-step.password", "not the password");
      await press(page, "button.member.two-step.confirm");
      await expect(byId(page, "note.field.member.two-step.password")).not.toBeEmpty();
      await fill(page, "member.two-step.password", member.password);
      await press(page, "button.member.two-step.confirm");
      await expect(byId(page, "dialog.member.two-step")).toHaveCount(0);
      await expect(off).toHaveCount(0);

      const again = await otherBrowser();
      await open(again, "/signin");
      await signIn(again, robin);
      await expect(again).toHaveURL("/now");
    });
  });
}

test.describe("on a computer", () => {
  test.use({ viewport: computer });

  test("a recovery code signs in once", async ({ page, member, otherBrowser }) => {
    const { recovery } = await turnOnTwoStep(page.request, member.password);
    const other = await otherBrowser();
    await open(other, "/signin");
    await signIn(other, member);
    await press(other, "button.code.kind");
    await enterCode(other, recovery[0]!);
    await expect(other).toHaveURL("/now");

    const third = await otherBrowser();
    await open(third, "/signin");
    await signIn(third, member);
    await press(third, "button.code.kind");
    await enterCode(third, recovery[0]!);
    await expect(byId(third, "note.second-step")).not.toBeEmpty();
    await enterCode(third, recovery[1]!);
    await expect(third).toHaveURL("/now");
  });

  test("Back leads to the password, and the code step starts over", async ({ page, member, otherBrowser }) => {
    const { app } = await turnOnTwoStep(page.request, member.password);
    const other = await otherBrowser();
    await open(other, "/signin");
    await signIn(other, member);
    await press(other, "link.back");
    await expect(byId(other, "button.signin")).toBeVisible();
    await expect(byId(other, "field.email").locator("input")).toHaveValue(member.email);
    await expect(byId(other, "field.password").locator("input")).toHaveValue("");
    await signIn(other, member);
    await enterCode(other, await app());
    await expect(other).toHaveURL("/now");
  });

  test("a new password by the emailed link still asks for a code", async ({ page, member, otherBrowser }) => {
    const { app } = await turnOnTwoStep(page.request, member.password);
    const other = await otherBrowser();
    await open(other, "/forgot-password");
    await fill(other, "email", member.email);
    await press(other, "button.submit");
    const { href } = await linkFromMail(member.email, "/reset-password");
    await other.goto(href);
    await expect(byId(other, "button.submit")).toBeVisible();
    await fill(other, "password", "another long password");
    await press(other, "button.submit");
    await expect(byId(other, "button.second-step")).toBeVisible();
    await enterCode(other, await app());
    await expect(other).toHaveURL("/now");
  });

  test("it is turned off again, with the password and a code", async ({ page, member, otherBrowser }) => {
    const { app } = await turnOnTwoStep(page.request, member.password);
    await open(page, "/me");
    await scrollTo(page, "button.two-step.turn-off");
    await press(page, "button.two-step.turn-off");
    await fill(page, "two-step.password", member.password);
    await fill(page, "two-step.code", await app());
    await press(page, "button.two-step.turn-off.confirm");
    await expect(byId(page, "button.two-step.on")).toBeVisible();

    const other = await otherBrowser();
    await open(other, "/signin");
    await signIn(other, member);
    await expect(other).toHaveURL("/now");
  });
});
