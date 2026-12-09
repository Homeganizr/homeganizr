import { setTimeout as sleep } from "node:timers/promises";
import type { Locator } from "@playwright/test";
import { addMemberWindow, agentsPanel, callTool, expireToken, makeToken, press, rpc, scrubTokens, toolNames } from "./agents";
import { createMember, expect, open, test, words } from "./support";
import { computer, phone } from "./tasks";
import { observeLive } from "./tasks";

/**
 * Words that would blame: nothing on this screen speaks of what was missed or left over, nor counts it. ("discarded" is
 * left out on purpose: it is in the plain name of the tool "Undo a completed or discarded task".)
 */
// A failing test leaves a snapshot of the page in test-results/ (error-context.md), which would hold the token that is
// shown once. It is hidden from the page before that snapshot is taken.
test.afterEach(async ({ page }) => {
  await scrubTokens(page);
});

const forbidden = /\b(missed|superseded|overdue|streak)\b/i;

for (const viewport of [phone, computer]) {
  test.describe(`agent access on House at ${viewport.width}px`, () => {
    test.use({ viewport });

    test("the owner switches agent access and single tools; another member's open House follows live and only reads", async ({ page, context, browser }) => {
      await createMember(context.request, { name: "Olive" });
      const ben = await addMemberWindow(context, browser, viewport);
      try {
        const bens = observeLive(ben.page);
        await open(ben.page, "/house", "House");
        await bens.connected();
        await open(page, "/house", "House");
        const mine = agentsPanel(page);
        const his = agentsPanel(ben.page);

        // A new household starts with agent access on and every tool allowed. The owner has switches; the member has none.
        await expect(mine.master).toBeChecked();
        await expect(his.master).toHaveCount(0);
        await expect(his.root.getByRole("switch")).toHaveCount(0);
        await expect(his.onLine).toBeVisible();
        await expect(his.root).toContainText(words("en", "agents.limits.allAllowed"));
        await expect(his.root).toContainText(words("en", "agents.limits.ownerOnly"));

        // Off: the owner's screen says so, and the other window follows without a reload.
        await press(mine.master);
        await expect(mine.master).not.toBeChecked();
        await expect(mine.offLine).toBeVisible();
        await expect(his.offLine).toBeVisible();
        await expect(his.onLine).toHaveCount(0);
        // Making a token is still possible while it is off, and the screen says so plainly.
        await expect(his.createKey).toBeVisible();
        await press(mine.master);
        await expect(mine.master).toBeChecked();
        await expect(his.onLine).toBeVisible();
        await expect(his.offLine).toHaveCount(0);

        // One tool off: the owner's list, the member's read-only list and the member's form all follow.
        await mine.chooseLimits.first().click();
        await expect(mine.tool("delete_task")).toBeChecked();
        await press(mine.tool("delete_task"));
        await expect(mine.tool("delete_task")).not.toBeChecked();
        await expect(his.root).toContainText(words("en", "agents.limits.someOff").replace("{{tools}}", words("en", "agents.tools.delete_task")));
        await his.seeLimits.click();
        const row = his.root.locator("li").filter({ hasText: words("en", "agents.tools.delete_task") });
        await expect(row.first()).toContainText(words("en", "agents.limits.offTag"));
        await expect(his.root.getByRole("switch")).toHaveCount(0);
        // The tool the household switched off cannot be chosen when making a token.
        await press(his.access("readWrite"));
        await his.toolsKey.click();
        const locked = his.tool("delete_task");
        await expect(locked).toBeDisabled();
        await expect(his.root).toContainText(words("en", "agents.form.switchedOff"));
        await expect(his.tool("complete_occurrence")).toBeEnabled();

        // The member's own request to change the limits is refused by the server, whatever the screen shows.
        const refused = await ben.page.request.patch("/api/v1/agent-settings", { data: { enabled: false } });
        expect(refused.status()).toBe(403);
        expect((await refused.json()).code).toBe("not_household_owner");

        // Back on: the same facts return.
        await press(mine.tool("delete_task"));
        await expect(mine.tool("delete_task")).toBeChecked();
        await expect(his.root).toContainText(words("en", "agents.limits.allAllowed"));
        await expect(his.tool("delete_task")).toBeEnabled();
        // nothing here talks about what was missed or left undone
        await expect(page.getByRole("main")).not.toContainText(forbidden);
      } finally {
        await ben.context.close();
      }
    });

    test("a member makes a token, sees it once, lists it, revokes it; nobody else sees it", async ({ page, context, browser, request }) => {
      await context.grantPermissions(["clipboard-read", "clipboard-write"]);
      await createMember(context.request, { name: "Olive" });
      const ben = await addMemberWindow(context, browser, viewport);
      try {
        await ben.context.grantPermissions(["clipboard-read", "clipboard-write"]);
        const other = await ben.context.newPage(); // the same member's second window
        const otherLive = observeLive(other);
        await open(other, "/house", "House");
        await otherLive.connected();
        await open(ben.page, "/house", "House");
        await open(page, "/house", "House");
        const bens = agentsPanel(ben.page);

        await expect(bens.root).toContainText(words("en", "agents.tokens.empty"));
        // The form starts on read-only and 90 days; the key needs a name.
        await expect(bens.access("read")).toBeChecked();
        await expect(bens.days("days90")).toBeChecked();
        await bens.createKey.click();
        await expect(bens.root.getByRole("status").filter({ hasText: words("en", "agents.form.noteNeedsName") })).toBeVisible();
        await expect(bens.nameField).toBeFocused();

        // Read-only: the tools that change something cannot be chosen.
        await bens.toolsKey.click();
        await expect(bens.tool("create_task")).toBeDisabled();
        await expect(bens.root.getByText(words("en", "agents.form.needsWrite")).first()).toBeVisible();
        await expect(bens.tool("get_now")).toBeEnabled();
        await press(bens.tool("list_rooms")); // leaves one reading tool out
        await expect(bens.root).toContainText(words("en", "agents.form.toolsChosen_other").replace("{{count}}", "7"));
        await bens.nameField.fill("Kitchen assistant");
        await press(bens.days("days30"));

        await bens.createKey.click();
        // Shown once, with the address and a Copy key; the form is replaced by it.
        await expect(bens.tokenField).toBeVisible();
        await expect(bens.createKey).toHaveCount(0);
        const secret = await bens.tokenField.inputValue();
        expect(secret.length).toBeGreaterThan(20);
        await expect(bens.addressField).toHaveValue(`${new URL(ben.page.url()).origin}/mcp`);
        await expect(bens.root).toContainText(words("en", "agents.once.text"));
        await bens.copyKey.click();
        await expect(bens.root.getByText(words("en", "agents.once.copied"), { exact: true })).toBeVisible();
        // compared as a yes or no: a failed comparison must not print the token
        expect((await ben.page.evaluate(() => navigator.clipboard.readText())) === secret, "Copy puts the token on the clipboard").toBe(true);
        // The other window of the same member lists it, but is never given the secret.
        const there = agentsPanel(other);
        await expect(there.row("Kitchen assistant")).toBeVisible();
        await expect(there.tokenField).toHaveCount(0);

        // Done clears it from the screen, for good.
        await bens.doneKey.click();
        await expect(bens.tokenField).toHaveCount(0);
        await expect(bens.addressField).toHaveCount(0);
        await expect(bens.nameField).toBeFocused();
        await ben.page.reload();
        await expect(bens.row("Kitchen assistant")).toBeVisible();
        const values = await ben.page.locator("input").evaluateAll((inputs) => inputs.map((input) => (input as HTMLInputElement).value));
        expect(values.includes(secret), "the token is not on the screen any more").toBe(false);

        // The list row: name, access, tools, how long it is good for, and that it was not used yet... then used.
        const row = bens.row("Kitchen assistant");
        await expect(row).toContainText(words("en", "agents.tokens.read"));
        await expect(row).toContainText("7 tools");
        await expect(row).toContainText(/Good until /);
        await expect(row).toContainText(words("en", "agents.tokens.notUsed"));

        // The agent can use it: reading tools only (health too), the one left out missing, and nothing that changes. Then the list says it was used.
        const names = await toolNames(request, secret);
        expect(names).toContain("get_now");
        expect(names).not.toContain("list_rooms");
        expect(names).not.toContain("create_task");

        await ben.page.reload();
        await expect(row).toContainText(/Last used /);

        // Another member of the household sees none of it, and cannot reach it by id.
        const olive = agentsPanel(page);
        await expect(olive.root).toContainText(words("en", "agents.tokens.empty"));
        await expect(olive.root.locator("li[data-row^='token:']")).toHaveCount(0);
        const ownTokens = (await (await context.request.get("/api/v1/agent-tokens")).json()) as { id: string }[];
        expect(ownTokens).toEqual([]);
        const bensTokens = (await (await ben.page.request.get("/api/v1/agent-tokens")).json()) as { id: string }[];
        expect((await context.request.delete(`/api/v1/agent-tokens/${bensTokens[0].id}`)).status()).toBe(404);

        // Revoking asks first, naming the token; Keep leaves it, Revoke stops it at once.
        await bens.root.getByRole("button", { name: "Revoke Kitchen assistant", exact: true }).click();
        const dialog = ben.page.getByRole("dialog");
        await expect(dialog).toContainText("Revoke Kitchen assistant?");
        await dialog.getByRole("button", { name: words("en", "agents.tokens.keepKey"), exact: true }).click();
        await expect(dialog).toHaveCount(0);
        expect((await toolNames(request, secret)).length).toBeGreaterThan(1);
        await bens.root.getByRole("button", { name: "Revoke Kitchen assistant", exact: true }).click();
        await dialog.getByRole("button", { name: words("en", "agents.tokens.revokeConfirmKey"), exact: true }).click();
        await expect(dialog).toHaveCount(0);
        await expect(row).toContainText(words("en", "agents.tokens.revoked"));
        await expect(row.getByRole("button")).toHaveCount(0);
        await expect(there.row("Kitchen assistant")).toContainText(words("en", "agents.tokens.revoked"));
        const gone = await rpc(request, secret, "tools/list");
        expect(gone.status).toBe(401);
        await expect(ben.page.getByRole("main")).not.toContainText(forbidden);
      } finally {
        await scrubTokens(...ben.context.pages());
        await ben.context.close();
      }
    });
  });
}

test.describe("agent tokens: the cap", () => {
  test.use({ viewport: computer });
  test("the eleventh active token is refused plainly, and a revoked one makes room", async ({ page, context }) => {
    test.setTimeout(150_000);
    await createMember(context.request, { name: "Olive" });
    for (let index = 0; index < 10; index++) await makeToken(context.request, { name: `Agent ${"ABCDEFGHIJ"[index]}`, access: "read" });
    await sleep(13_000); // the write limit (10 a minute, a burst of 5) has been used up making them
    await open(page, "/house", "House");
    const panel = agentsPanel(page);
    await expect(panel.root.locator("li[data-row^='token:']")).toHaveCount(10);
    await panel.nameField.fill("One too many");
    await panel.createKey.click();
    const note = panel.root.getByRole("status").filter({ hasText: /\S/ });
    await expect(note).toContainText("10 access tokens");
    await expect(panel.tokenField).toHaveCount(0);
    await expect(panel.root.locator("li[data-row^='token:']")).toHaveCount(10);
    // nothing blames: the line says what to do
    await expect(note).toContainText(/Revoke one/);
    await expect(note).not.toContainText(forbidden);

    // revoke one: the eleventh is accepted
    await panel.root.getByRole("button", { name: "Revoke Agent A", exact: true }).click();
    await page.getByRole("dialog").getByRole("button", { name: words("en", "agents.tokens.revokeConfirmKey"), exact: true }).click();
    await expect(panel.row("Agent A")).toContainText(words("en", "agents.tokens.revoked"));
    await sleep(13_000);
    await panel.createKey.click();
    await expect(panel.tokenField).toBeVisible();
    await panel.doneKey.click();
    await expect(panel.row("One too many")).toBeVisible();
  });

  test("a token that has run out stays listed with a plain tag and no key, and does not count", async ({ page, context }) => {
    await createMember(context.request, { name: "Olive" });
    const old = await makeToken(context.request, { name: "Old helper", access: "read" });
    expireToken(old.token.id);
    await open(page, "/house", "House");
    const row = agentsPanel(page).row("Old helper");
    await expect(row).toContainText(words("en", "agents.tokens.expired"));
    await expect(row).toContainText(/Ran out on /);
    await expect(row.getByRole("button")).toHaveCount(0);
    await expect(page.getByRole("main")).not.toContainText(forbidden);
  });
});

/** Every part of the panel sits inside the screen, and nothing in it is cut off by its own box. */
async function expectNothingClips(root: Locator, label: string) {
  const problems = await root.evaluate((panel) => {
    const out: string[] = [];
    const wide = innerWidth;
    if (document.documentElement.scrollWidth > wide) out.push(`page scrolls sideways (${document.documentElement.scrollWidth} > ${wide})`);
    for (const node of [panel, ...panel.querySelectorAll<HTMLElement>("*")] as HTMLElement[]) {
      const box = node.getBoundingClientRect();
      if (box.width === 0 || box.height === 0) continue;
      const own = (node.textContent ?? "").trim().slice(0, 30);
      if (box.right > wide + 0.5 || box.left < -0.5) out.push(`outside the screen: <${node.tagName.toLowerCase()}> "${own}"`);
      const style = getComputedStyle(node);
      const hides = style.overflowX === "hidden" || style.overflowX === "clip" || style.overflow === "hidden";
      // a one-pixel box is a visually hidden control (the input of a switch), not text
      if (hides && node.tagName !== "INPUT" && node.clientWidth > 2 && node.scrollWidth > node.clientWidth + 1) out.push(`clipped: <${node.tagName.toLowerCase()}> "${own}" (${node.scrollWidth} > ${node.clientWidth})`);
      if (node.clientWidth > 2 && node.scrollHeight > node.clientHeight + 1 && (style.overflowY === "hidden" || style.overflowY === "clip")) out.push(`clipped tall: <${node.tagName.toLowerCase()}> "${own}"`);
    }
    return out;
  });
  expect(problems, label).toEqual([]);
}

for (const language of ["fr", "es"] as const) {
  test.describe(`the Agents panel in ${language} at 320px and 375px`, () => {
    for (const width of [320, 375]) {
      test(`nothing clips at ${width}px`, async ({ page, context }) => {
        await page.setViewportSize({ width, height: 800 });
        await createMember(context.request, { name: "Olive", language });
        const long = "Assistant de la cuisine et du salon de la maison de campagne";
        await makeToken(context.request, { name: long.slice(0, 60), access: "read_write" });
        await makeToken(context.request, { name: "Ancien", access: "read" }).then((made) => expireToken(made.token.id));
        const revoked = await makeToken(context.request, { name: "Retiré", access: "read" });
        expect((await context.request.delete(`/api/v1/agent-tokens/${revoked.token.id}`)).status()).toBe(204);
        await open(page, "/house", words(language, "screens.house.title"));
        const panel = agentsPanel(page, language);
        await expect(panel.root).toBeVisible();
        await panel.chooseLimits.first().click();
        await expect(panel.tool("delete_task")).toBeVisible();
        await panel.toolsKey.click();
        await press(panel.access("readWrite"));
        await expectNothingClips(panel.root, `${language} ${width}px, limits and form open`);
        // a token's secret is shown once; the block holds the long address and token
        await panel.nameField.fill("Cuisine");
        await panel.createKey.click();
        await expect(panel.tokenField).toBeVisible();
        await expectNothingClips(panel.root, `${language} ${width}px, token shown once`);
        await panel.doneKey.click();
        await expectNothingClips(panel.root, `${language} ${width}px, list`);
      });
    }
  });
}

test("a token cannot be read twice, and a member of another household never sees these tokens", async ({ context, browser, request }) => {
  await createMember(context.request, { name: "Olive" });
  const mine = await makeToken(context.request, { name: "Private one" });
  const listed = (await (await context.request.get("/api/v1/agent-tokens")).json()) as Record<string, unknown>[];
  expect(listed).toHaveLength(1);
  expect(JSON.stringify(listed).includes(mine.secret), "the list never holds the token").toBe(false);
  expect(Object.keys(listed[0])).not.toContain("secret");

  const other = await browser.newContext({ locale: "en-US", extraHTTPHeaders: { "X-Forwarded-For": "10.77.1.2" } });
  try {
    await createMember(other.request, { name: "Zed" });
    expect(await (await other.request.get("/api/v1/agent-tokens")).json()).toEqual([]);
    expect((await other.request.delete(`/api/v1/agent-tokens/${mine.token.id}`)).status()).toBe(404);
    // still working for its own member
    expect(await callTool(request, mine.secret, "get_now")).toMatchObject({ isError: false });
  } finally {
    await other.close();
  }
});
