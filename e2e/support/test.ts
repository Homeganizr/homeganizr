import { expect, test as base, type BrowserContext, type Page } from "@playwright/test";
import { setUpHousehold, type Member } from "./api";
import { startServer, type Server } from "./server";

export { expect };

export const phone = { width: 375, height: 812 };
export const computer = { width: 1280, height: 800 };
export const sizes = [phone, computer];

/**
 * What no page may do: break the Content-Security-Policy, throw, or ask another host for something. The app must work
 * without the internet, and a member's browser must talk to nobody else.
 */
async function watch(context: BrowserContext, origin: string, faults: string[]) {
  const { host: ours } = new URL(origin);
  context.on("request", (request) => {
    const { protocol, host, href } = new URL(request.url());
    if (/^(https?|wss?):$/.test(protocol) && host !== ours) faults.push(`a request to another host: ${href}`);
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
  /** The server of this test alone. */
  server: Server;
  faults: string[];
  /** Opens another browser: its own cookies and storage, at the size of the test. */
  otherBrowser: () => Promise<Page>;
};

/** A test with a new server, which waits for its first run. */
export const test = base.extend<Fixtures>({
  server: async ({}, use) => {
    const server = await startServer();
    await use(server);
    await server.stop();
  },
  baseURL: async ({ server }, use) => use(server.origin),
  faults: [
    async ({}, use) => {
      const faults: string[] = [];
      await use(faults);
      expect(faults, "the page broke no rule").toEqual([]);
    },
    { auto: true },
  ],
  context: async ({ context, server, faults }, use) => {
    await watch(context, server.origin, faults);
    await use(context);
  },
  otherBrowser: async ({ browser, viewport, faults, server, locale }, use) => {
    const opened: BrowserContext[] = [];
    await use(async () => {
      const context = await browser.newContext({ viewport, baseURL: server.origin, locale });
      opened.push(context);
      await watch(context, server.origin, faults);
      return context.newPage();
    });
    for (const context of opened) await context.close();
  },
});

/** A test that starts signed in, as the owner of the household. */
export const signedIn = test.extend<{ member: Member }>({
  member: [async ({ context }, use) => use(await setUpHousehold(context.request)), { auto: true }],
});
