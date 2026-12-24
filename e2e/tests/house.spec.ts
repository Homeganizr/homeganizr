import type { APIRequestContext } from "@playwright/test";
import { byId, fill, open, press, pressOn, scrollTo, signIn } from "../support/app";
import { computer, expect, signedIn as test } from "../support/test";

test.use({ viewport: computer });

/** What the agents' endpoint answers to a token. An error never holds the token, as Playwright's own would. */
async function askAsAgent(request: APIRequestContext, token: string): Promise<number> {
  try {
    const answer = await request.post("/mcp", {
      headers: { Authorization: `Bearer ${token}`, Accept: "application/json, text/event-stream" },
      data: { jsonrpc: "2.0", id: 1, method: "tools/list" },
    });
    return answer.status();
  } catch {
    throw new Error("the request to /mcp failed");
  }
}

test("a token for an agent is shown once, works, and is refused once revoked", async ({ page, member }) => {
  await open(page, "/house");
  await scrollTo(page, "field.token.name");
  await fill(page, "token.name", "Kitchen assistant");
  await fill(page, "token.password", member.password);
  await press(page, "button.token.create");
  await expect(byId(page, "section.token-once")).toBeVisible();
  // The input over a field has the field's text once the field has had the focus.
  const shown = byId(page, "field.token.secret").locator("input");
  await press(page, "field.token.secret");
  // Compared here: a failed assertion must not print the token.
  await expect.poll(async () => (await shown.inputValue()).startsWith("hgz_"), "the token is shown").toBe(true);
  const token = await shown.inputValue();
  expect(await askAsAgent(page.request, token)).toBe(200);

  await page.reload();
  await expect(byId(page, "heading.page")).toBeVisible();
  await scrollTo(page, "field.token.name");
  await expect(byId(page, "section.token-once")).toHaveCount(0);
  const revoke = page.locator('[flt-semantics-identifier^="button.token.revoke."]');
  await expect(revoke).toHaveCount(1);
  await pressOn(revoke);
  await press(page, "button.token.revoke.confirm");
  await expect(revoke).toHaveCount(0);
  expect(await askAsAgent(page.request, token)).toBe(401);
});

test("'Sign out everywhere else' ends the other window's session, not this one's", async ({
  page,
  member,
  otherBrowser,
}) => {
  const other = await otherBrowser();
  await open(other, "/signin");
  await signIn(other, member);
  await expect(other).toHaveURL("/now");

  await open(page, "/house");
  await scrollTo(page, "button.devices.sign-out-others");
  await expect(page.locator('[flt-semantics-identifier^="row.device."]')).toHaveCount(2);
  await press(page, "button.devices.sign-out-others");
  await press(page, "button.sign-out-others.confirm");
  await expect(byId(other, "button.signin")).toBeVisible();
  await expect(page.locator('[flt-semantics-identifier^="row.device."]')).toHaveCount(1);
  await open(page, "/now");
  await expect(page).toHaveURL("/now");
});

test("French stays after a reload", async ({ page }) => {
  await open(page, "/house");
  await scrollTo(page, "choice.language.fr");
  const saved = page.waitForResponse(
    (answer) => answer.url().endsWith("/api/v1/me") && answer.request().method() === "PATCH",
  );
  await press(page, "choice.language.fr");
  expect((await saved).ok()).toBe(true);
  await expect(page.locator("html")).toHaveAttribute("lang", "fr");
  await page.reload();
  await expect(byId(page, "heading.page")).toHaveText("Maison");
  await expect(page.locator("html")).toHaveAttribute("lang", "fr");
});
