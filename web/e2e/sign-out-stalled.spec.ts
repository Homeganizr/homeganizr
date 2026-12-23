/**
 * A browser gives one server only six connections (HTTP/1.1), shared by every tab. Counts that are never answered must
 * not take them all, or the sign-out never leaves the browser. Only a real server behind a real browser shows this: the
 * app is opened through a proxy of this spec's own, which passes everything on and never answers a count.
 */
import { createServer, request as forward, type Server } from "node:http";
import { connect } from "node:net";
import type { APIRequestContext, BrowserContext, Page } from "@playwright/test";
import { expect } from "./support";
import { createPath } from "./places";
import { computer, signedIn } from "./tasks";

type Stall = { url: string; counts: string[]; signOuts: number; close: () => void };

async function stallingProxy(target: URL): Promise<Stall> {
  const sockets = new Set<{ destroy: () => void }>();
  const stall: Stall = { url: "", counts: [], signOuts: 0, close: () => undefined };
  const server: Server = createServer((request, response) => {
    if (request.url?.endsWith("/quantity-changes")) {
      stall.counts.push(request.url);
      return;
    }
    if (request.method === "DELETE" && request.url === "/api/v1/session") stall.signOuts += 1;
    const onward = forward(
      { host: target.hostname, port: target.port, method: request.method, path: request.url, headers: request.headers },
      (answer) => {
        response.writeHead(answer.statusCode!, answer.headers);
        answer.pipe(response);
      },
    );
    onward.on("error", () => response.destroy());
    request.pipe(onward);
  });
  server.on("connection", (socket) => {
    sockets.add(socket);
    socket.on("close", () => sockets.delete(socket));
  });
  // The live connection (and the dev server's own) pass through as they are.
  server.on("upgrade", (request, socket, head) => {
    const onward = connect(Number(target.port), target.hostname, () => {
      const headers = request.rawHeaders
        .map((value, at) => (at % 2 === 0 ? `${value}: ${request.rawHeaders[at + 1]}` : null))
        .filter(Boolean);
      onward.write(`${request.method} ${request.url} HTTP/1.1\r\n${headers.join("\r\n")}\r\n\r\n`);
      onward.write(head);
      socket.pipe(onward).pipe(socket);
    });
    sockets.add(onward);
    onward.on("error", () => socket.destroy());
    socket.on("error", () => onward.destroy());
  });
  await new Promise<void>((resolve) => server.listen(0, "localhost", resolve));
  stall.url = `http://localhost:${(server.address() as { port: number }).port}`;
  stall.close = () => {
    sockets.forEach((socket) => socket.destroy());
    server.close();
  };
  return stall;
}

const names = ["Bolts", "Bulbs", "Fuses", "Glue", "Nails", "Rope", "Tape", "Wire"];

async function shelfOfEight(request: APIRequestContext) {
  const [garage] = await createPath(request, ["Garage"]);
  for (const name of names) {
    const response = await request.post("/api/v1/items", { data: { place_id: garage, name, quantity: 1 } });
    expect(response.status(), await response.text()).toBe(201);
  }
  return garage!;
}

const signOutKey = (page: Page) => page.getByRole("button", { name: "Sign out" }).first();
const notSaved = "A count may not have been saved.";

/** Waits for the server to have the sign-out, well inside the 10 s after which the app gives it up. */
async function received(stall: Stall) {
  await expect.poll(() => stall.signOuts, { timeout: 8_000 }).toBe(1);
}

/** Signs out from `page` and waits for the server to have it, the sign-in screen to say so. */
async function signsOut(page: Page, stall: Stall) {
  await signOutKey(page).click();
  await received(stall);
  await expect(page.getByRole("heading", { level: 1, name: "Welcome home" })).toBeVisible();
  await expect(page.getByText(notSaved)).toBeVisible();
}

/** Presses Sign out and closes the tabs while it still waits for the counts. */
async function signsOutAndCloses(page: Page, stall: Stall, ...others: Page[]) {
  await signOutKey(page).click();
  await page.waitForTimeout(500);
  expect(stall.signOuts).toBe(0);
  await Promise.all([page, ...others].map((tab) => tab.close({ runBeforeUnload: true })));
  await received(stall);
}

/** Presses "+" on the first `items` and lets the requests go out. */
async function stallCounts(page: Page, stall: Stall, items: string[]) {
  const before = stall.counts.length;
  for (const name of items) await page.getByRole("button", { name: `One more ${name}`, exact: true }).click();
  await page.waitForTimeout(1_500);
  expect(stall.counts.length).toBeGreaterThan(before);
}

signedIn.describe("signing out while counts are never answered", () => {
  signedIn.use({ viewport: computer });
  let stall: Stall;
  let garage: string;
  signedIn.beforeEach(async ({ baseURL, page, context }) => {
    stall = await stallingProxy(new URL(baseURL!));
    garage = await shelfOfEight(context.request);
    await page.goto(`${stall.url}/things/${garage}`);
  });
  signedIn.afterEach(() => stall.close());

  signedIn("one press reaches the server, with eight counts stalled", async ({ page }) => {
    await stallCounts(page, stall, names);
    await signsOut(page, stall);
  });

  for (const stalled of [6, 8]) {
    signedIn(`and when the tab is closed right after it, with ${stalled} counts stalled`, async ({ page }) => {
      await stallCounts(page, stall, names.slice(0, stalled));
      await signsOutAndCloses(page, stall);
    });
  }

  async function twoTabs(page: Page, context: BrowserContext) {
    const other = await context.newPage();
    await other.goto(`${stall.url}/things/${garage}`);
    await stallCounts(other, stall, names.slice(0, 4));
    await stallCounts(page, stall, names.slice(4));
    return other;
  }

  signedIn("and with them stalled in two tabs", async ({ page, context }) => {
    const other = await twoTabs(page, context);
    await signsOut(page, stall);
    // The other tab gave its counts up, and says so where it now is.
    await expect(other.getByRole("heading", { level: 1, name: "Welcome home" })).toBeVisible();
    await expect(other.getByText(notSaved)).toBeVisible();
  });

  signedIn("and with them stalled in two tabs that are both closed", async ({ page, context }) => {
    const other = await twoTabs(page, context);
    await signsOutAndCloses(page, stall, other);
  });
});

signedIn.describe("a count still waiting to be sent", () => {
  signedIn.use({ viewport: computer });

  for (const leaving of ["hidden", "closed"]) {
    signedIn(`is saved when the page is ${leaving}`, async ({ page, context }) => {
      const garage = await shelfOfEight(context.request);
      await page.goto(`/things/${garage}`);
      await page.getByRole("button", { name: "One more Bolts", exact: true }).click();
      if (leaving === "closed") await page.close({ runBeforeUnload: true });
      else
        await page.evaluate(() => {
          Object.defineProperty(document, "visibilityState", { configurable: true, get: () => "hidden" });
          document.dispatchEvent(new Event("visibilitychange"));
        });
      await expect
        .poll(async () => {
          const response = await context.request.get(`/api/v1/places/${garage}/items`);
          const { items } = (await response.json()) as { items: { name: string; quantity: number }[] };
          return items.find((item) => item.name === "Bolts")?.quantity;
        })
        .toBe(2);
    });
  }
});
