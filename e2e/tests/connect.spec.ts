import { createHash, randomBytes } from "node:crypto";
import type { APIRequestContext, Page } from "@playwright/test";
import { turnOnTwoStep } from "../support/api";
import { open, press, scrollTo } from "../support/app";
import { expect, signedIn as test, sizes } from "../support/test";

const name = "Kitchen helper";

/**
 * An assistant that knows only the address of the server, as a member gives it. It finds the rest as every client does.
 * It is sent back to an address of the server itself: a browser of these tests may ask no other host for anything.
 */
async function assistant(request: APIRequestContext, origin: string) {
  const list = { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "list_tasks", arguments: {} } };
  const call = (token?: string) =>
    request.post("/mcp", {
      data: list,
      headers: {
        Accept: "application/json, text/event-stream",
        ...(token ? { Authorization: `Bearer ${token}` } : {}),
      },
    });

  const refused = await call();
  expect(refused.status()).toBe(401);
  const described = /resource_metadata="([^"]+)"/.exec(refused.headers()["www-authenticate"]!)![1]!;
  const resource = await (await request.get(described)).json();
  expect(resource.authorization_servers).toEqual([origin]);
  const server = await (await request.get(`${origin}/.well-known/oauth-authorization-server`)).json();

  const redirect = `${origin}/assistant-callback`;
  const registered = await request.post(server.registration_endpoint, {
    data: { client_name: name, redirect_uris: [redirect] },
  });
  const { client_id } = await registered.json();
  const verifier = randomBytes(32).toString("base64url");
  const page = `${server.authorization_endpoint}?${new URLSearchParams({
    response_type: "code",
    client_id,
    redirect_uri: redirect,
    state: "from the assistant",
    scope: resource.scopes_supported.join(" "),
    code_challenge: createHash("sha256").update(verifier).digest("base64url"),
    code_challenge_method: "S256",
    resource: resource.resource,
  })}`;

  return {
    page,
    call,
    /** Does what sends the browser back, and gives what it brings. */
    async sentBack(browser: Page, answer: () => Promise<void>) {
      const back = browser.waitForRequest((asked) => asked.url().startsWith(`${redirect}?`));
      await answer();
      const brought = new URL((await back).url()).searchParams;
      expect(brought.get("state")).toBe("from the assistant");
      expect(brought.get("iss")).toBe(origin);
      return brought;
    },
    async token(code: string) {
      const answer = await request.post(server.token_endpoint, {
        form: { grant_type: "authorization_code", code, client_id, redirect_uri: redirect, code_verifier: verifier },
      });
      expect(answer.status()).toBe(200);
      return (await answer.json()) as { access_token: string; scope: string };
    },
  };
}

/** The page fits the window: nothing is cut off at its side. */
async function expectFits(page: Page) {
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth)).toBe(true);
}

async function giveCredentials(page: Page, email: string, password: string) {
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(password);
  await page.getByRole("button", { name: "Continue" }).click();
}

for (const viewport of sizes) {
  test.describe(`at ${viewport.width}px`, () => {
    test.use({ viewport });

    test("an assistant is connected on the server's own page, and Me ends it", async ({
      page,
      member,
      otherBrowser,
      server,
    }) => {
      await open(page, "/me");
      await scrollTo(page, "section.agent-connections");
      const row = page.locator('[flt-semantics-identifier^="row.connection."]').filter({ hasText: name });
      await expect(row).toHaveCount(0);

      const browser = await otherBrowser();
      const helper = await assistant(browser.request, server.origin);
      await browser.goto(helper.page);
      await expect(browser.getByText(name)).toBeVisible();
      await expectFits(browser);
      await giveCredentials(browser, member.email, "not the password");
      await expect(browser.getByRole("alert")).toBeVisible();
      await expect(browser.getByLabel("Password")).toHaveValue("");
      await giveCredentials(browser, member.email, member.password);

      await expect(browser.getByRole("radio", { name: "Read-only" })).toBeChecked();
      await expectFits(browser);
      await browser.getByRole("radio", { name: "Read and write" }).check();
      const brought = await helper.sentBack(browser, () => browser.getByRole("button", { name: "Approve" }).click());
      const token = await helper.token(brought.get("code")!);
      expect(token.scope).toBe("read write");
      expect((await helper.call(token.access_token)).status()).toBe(200);

      // The window that was open all along hears of it.
      const end = page.locator('[flt-semantics-identifier^="button.connection.end."]');
      await expect(end).toHaveCount(1);
      await expect(row).toHaveCount(1);
      await press(page, (await end.getAttribute("flt-semantics-identifier"))!);
      await press(page, "button.connection.end.confirm");
      await expect(end).toHaveCount(0);
      expect((await helper.call(token.access_token)).status()).toBe(401);
    });

    test("with two-step sign-in the page asks for a code, and the member can refuse", async ({
      page,
      member,
      otherBrowser,
      server,
    }) => {
      const { app } = await turnOnTwoStep(page.request, member.password);
      const browser = await otherBrowser();
      const helper = await assistant(browser.request, server.origin);
      await browser.goto(helper.page);
      await giveCredentials(browser, member.email, member.password);
      await browser.getByLabel("Code").fill("000000");
      await browser.getByRole("button", { name: "Continue" }).click();
      await expect(browser.getByRole("alert")).toBeVisible();
      await expectFits(browser);
      await browser.getByLabel("Code").fill(await app());
      await browser.getByRole("button", { name: "Continue" }).click();
      const brought = await helper.sentBack(browser, () => browser.getByRole("button", { name: "Refuse" }).click());
      expect(brought.get("error")).toBe("access_denied");
      expect(brought.has("code")).toBe(false);

      await open(page, "/me");
      await scrollTo(page, "section.agent-connections");
      await expect(page.locator('[flt-semantics-identifier^="button.connection.end."]')).toHaveCount(0);
    });
  });
}
