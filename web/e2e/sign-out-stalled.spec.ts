/**
 * A browser gives one server only six connections (HTTP/1.1), shared by every tab. Counts that are never answered must
 * not take them all, or the sign-out never leaves the browser. Only a real server behind a real browser shows this: the
 * app is opened through a proxy of this spec's own, which passes everything on and never answers a count.
 */
import { createServer, request as forward, type Server } from "node:http";
import { connect } from "node:net";
import type { APIRequestContext, Page } from "@playwright/test";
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

async function countAll(page: Page) {
  for (const name of names) await page.getByRole("button", { name: `One more ${name}`, exact: true }).click();
}

/** Signs out from `page` and waits for the server to have it, the sign-in screen to say so. */
async function signsOut(page: Page, stall: Stall) {
  await page.getByRole("button", { name: "Sign out" }).first().click();
  await expect.poll(() => stall.signOuts, { timeout: 8_000 }).toBe(1);
  await expect(page.getByRole("heading", { level: 1, name: "Welcome home" })).toBeVisible();
  await expect(page.getByText("A count may not have been saved.")).toBeVisible();
}

signedIn.describe("signing out while counts are never answered", () => {
  signedIn.use({ viewport: computer });
  let stall: Stall;
  signedIn.beforeEach(async ({ baseURL }) => {
    stall = await stallingProxy(new URL(baseURL!));
  });
  signedIn.afterEach(() => stall.close());

  signedIn("one press reaches the server, with eight counts stalled", async ({ page, context }) => {
    const garage = await shelfOfEight(context.request);
    await page.goto(`${stall.url}/things/${garage}`);
    await countAll(page);
    await expect.poll(() => stall.counts.length).toBeGreaterThan(0);
    await page.waitForTimeout(1_500);
    await signsOut(page, stall);
  });

  signedIn("and with them stalled in another tab, after it was hidden", async ({ page, context }) => {
    const garage = await shelfOfEight(context.request);
    const other = await context.newPage();
    await other.goto(`${stall.url}/things/${garage}`);
    await countAll(other);
    await other.evaluate(() => {
      Object.defineProperty(document, "visibilityState", { configurable: true, get: () => "hidden" });
      document.dispatchEvent(new Event("visibilitychange"));
    });
    await expect.poll(() => stall.counts.length).toBeGreaterThan(0);
    await page.goto(`${stall.url}/things/${garage}`);
    await page.getByRole("button", { name: "One more Bolts", exact: true }).click();
    await page.waitForTimeout(1_500);
    await signsOut(page, stall);
  });
});
