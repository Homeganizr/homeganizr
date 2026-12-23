/**
 * Sign-out waits only a little for counts that are slow: one press ends the session, and so does closing the tab right
 * after it. The app is opened through a proxy of this spec's own, which passes everything on and holds each count back
 * for longer than sign-out waits.
 */
import { createServer, request as forward, type Server } from "node:http";
import { connect } from "node:net";
import { expect } from "./support";
import { createPath } from "./places";
import { computer, signedIn } from "./tasks";

/** Longer than the 3 s sign-out waits. */
const countDelayMs = 5_000;

type Slow = { url: string; counts: number; signOuts: number; close: () => void };

async function slowProxy(target: URL): Promise<Slow> {
  const sockets = new Set<{ destroy: () => void }>();
  const slow: Slow = { url: "", counts: 0, signOuts: 0, close: () => undefined };
  const server: Server = createServer((request, response) => {
    const pass = () => {
      const onward = forward(
        {
          host: target.hostname,
          port: target.port,
          method: request.method,
          path: request.url,
          headers: request.headers,
        },
        (answer) => {
          response.writeHead(answer.statusCode!, answer.headers);
          answer.pipe(response);
        },
      );
      onward.on("error", () => response.destroy());
      request.pipe(onward);
    };
    if (request.method === "DELETE" && request.url === "/api/v1/session") slow.signOuts += 1;
    if (!request.url?.endsWith("/quantity-changes")) return pass();
    slow.counts += 1;
    setTimeout(pass, countDelayMs);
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
  slow.url = `http://localhost:${(server.address() as { port: number }).port}`;
  slow.close = () => {
    sockets.forEach((socket) => socket.destroy());
    server.close();
  };
  return slow;
}

signedIn.describe("signing out while counts are slow", () => {
  signedIn.use({ viewport: computer });
  const names = ["Bolts", "Bulbs"];
  let slow: Slow;
  signedIn.beforeEach(async ({ baseURL, page, context }) => {
    slow = await slowProxy(new URL(baseURL!));
    const [garage] = await createPath(context.request, ["Garage"]);
    for (const name of names) {
      const response = await context.request.post("/api/v1/items", { data: { place_id: garage, name, quantity: 1 } });
      expect(response.status(), await response.text()).toBe(201);
    }
    await page.goto(`${slow.url}/things/${garage}`);
    for (const name of names) await page.getByRole("button", { name: `One more ${name}`, exact: true }).click();
    await expect.poll(() => slow.counts).toBe(names.length);
  });
  signedIn.afterEach(() => slow.close());

  signedIn("one press sends one sign-out, after about three seconds", async ({ page }) => {
    const pressed = Date.now();
    await page.getByRole("button", { name: "Sign out" }).first().click();
    await expect.poll(() => slow.signOuts, { intervals: [100] }).toBe(1);
    expect(Date.now() - pressed).toBeGreaterThan(2_500);
    expect(Date.now() - pressed).toBeLessThan(countDelayMs);
    await expect(page.getByRole("heading", { level: 1, name: "Welcome home" })).toBeVisible();
    await expect(page.getByText("A count may not have been saved.")).toBeVisible();
    expect(slow.signOuts).toBe(1);
  });

  signedIn("closing the tab right after the press sends it at once", async ({ page, context }) => {
    await page.getByRole("button", { name: "Sign out" }).first().click();
    await page.waitForTimeout(500);
    expect(slow.signOuts).toBe(0);
    await page.close({ runBeforeUnload: true });
    await expect.poll(() => slow.signOuts, { timeout: 1_500 }).toBe(1);
    await expect.poll(async () => (await context.request.get("/api/v1/me")).status()).toBe(401);
    expect(slow.signOuts).toBe(1);
  });
});
