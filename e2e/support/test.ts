import { randomInt } from "node:crypto";
import { expect, test as base, type BrowserContext, type Page } from "@playwright/test";
import { createMember, type Member } from "./api";

export { expect };

export const phone = { width: 375, height: 812 };
export const computer = { width: 1280, height: 800 };
export const sizes = [phone, computer];

/** A network address of its own, so that the limits kept per address never couple two tests. */
const ownAddress = () => ({
  "X-Forwarded-For": `10.${randomInt(0, 256)}.${randomInt(0, 256)}.${randomInt(1, 255)}`,
});

/**
 * What no page may do: break the Content-Security-Policy, throw, or ask another host for something. The app must work
 * without the internet, and a member's browser must talk to nobody else.
 */
async function watch(context: BrowserContext, faults: string[]) {
  const origin = new URL(process.env.E2E_ORIGIN!);
  context.on("request", (request) => {
    const { protocol, host, href } = new URL(request.url());
    if (/^(https?|wss?):$/.test(protocol) && host !== origin.host) faults.push(`a request to another host: ${href}`);
  });
  const mark = "broke the Content-Security-Policy:";
  context.on("console", (message) => {
    if (message.text().startsWith(mark)) faults.push(message.text());
  });
  context.on("weberror", (error) => faults.push(`an uncaught error: ${error.error().stack ?? error.error()}`));
  await context.addInitScript((mark) => {
    document.addEventListener("securitypolicyviolation", ({ effectiveDirective, blockedURI, sourceFile, lineNumber }) =>
      console.error(mark, effectiveDirective, blockedURI, `at ${sourceFile}:${lineNumber}`),
    );
  }, mark);
}

type Fixtures = {
  faults: string[];
  /** Opens another browser: its own cookies, storage and network address, at the size of the test. */
  otherBrowser: () => Promise<Page>;
};

/** A test with nobody signed in. */
export const test = base.extend<Fixtures>({
  extraHTTPHeaders: async ({}, use) => use(ownAddress()),
  faults: [
    async ({}, use) => {
      const faults: string[] = [];
      await use(faults);
      expect(faults, "the page broke no rule").toEqual([]);
    },
    { auto: true },
  ],
  context: async ({ context, faults }, use) => {
    await watch(context, faults);
    await use(context);
  },
  otherBrowser: async ({ browser, viewport, faults, baseURL, locale }, use) => {
    const opened: BrowserContext[] = [];
    await use(async () => {
      const context = await browser.newContext({ viewport, baseURL, locale, extraHTTPHeaders: ownAddress() });
      opened.push(context);
      await watch(context, faults);
      return context.newPage();
    });
    for (const context of opened) await context.close();
  },
});

/** A test that starts signed in, as the owner of a household of its own. */
export const signedIn = test.extend<{ member: Member }>({
  member: [async ({ context }, use) => use(await createMember(context.request)), { auto: true }],
});
