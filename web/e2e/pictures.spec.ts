import type { APIRequestContext, Browser, Locator, Page } from "@playwright/test";
import { blue, green, phonePhoto, plainPicture, red } from "./pictures";
import { createPath } from "./places";
import { expect, newBrowserContext, open, signedIn, words, type Member } from "./support";
import { computer, listPlaces, observeLive, phone, signInAs } from "./tasks";

type File = { name: string; mimeType: string; buffer: Buffer };
const png = (buffer: Buffer): File => ({ name: "picture.png", mimeType: "image/png", buffer });

const image = (scope: Page | Locator, name: string) => scope.getByRole("img", { name: `Picture of ${name}` });
const row = (page: Page, name: string) =>
  page.locator("main li").filter({ has: page.getByRole("link", { name, exact: true }) });
const addKey = (page: Page, touch: boolean) =>
  page.getByRole("button", { name: touch ? "Choose a file" : "Add a picture", exact: true });
const replaceKey = (page: Page, touch: boolean) =>
  page.getByRole("button", { name: touch ? "Choose a file to replace the picture" : "Replace the picture" });
const removeKey = (page: Page) => page.getByRole("button", { name: "Remove the picture", exact: true });

/** Presses a key and answers the file chooser it opens, as a person does. */
async function choose(page: Page, key: Locator, file: File) {
  const chooser = page.waitForEvent("filechooser");
  await key.click();
  await (await chooser).setFiles(file);
}

async function remove(page: Page, name: string) {
  let removals = 0;
  page.on("request", (request) => {
    if (request.method() === "DELETE" && request.url().endsWith("/picture")) removals++;
  });
  await removeKey(page).click();
  const dialog = page.getByRole("dialog");
  await expect(dialog).toContainText(`The picture of ${name} is erased`);
  await expect(dialog.getByRole("button", { name: words("en", "picture.keepKey") })).toBeFocused();
  await page.keyboard.press("Escape");
  await expect(dialog).toHaveCount(0);
  await expect(image(page, name)).toBeVisible();
  expect(removals).toBe(0);
  await removeKey(page).click();
  await dialog.getByRole("button", { name: "Remove picture" }).click();
  await expect(dialog).toHaveCount(0);
  await expect(image(page, name)).toHaveCount(0);
  await expect(page.getByText("Picture removed.")).toBeVisible();
}

/** The colour in the middle of the upper half of a picture that loaded. */
async function topColour(picture: Locator) {
  await expect.poll(() => picture.evaluate((one: HTMLImageElement) => one.naturalWidth)).toBeGreaterThan(0);
  return picture.evaluate((one: HTMLImageElement) => {
    const canvas = document.createElement("canvas");
    canvas.width = one.naturalWidth;
    canvas.height = one.naturalHeight;
    const context = canvas.getContext("2d")!;
    context.drawImage(one, 0, 0);
    const [r, g, b] = context.getImageData(canvas.width / 2, canvas.height / 4, 1, 1).data;
    return r! > 150 && g! < 100 ? "red" : b! > 150 && r! < 100 ? "blue" : g! > 120 && r! < 100 ? "green" : "other";
  });
}

async function createItem(request: APIRequestContext, placeId: string, name: string) {
  const response = await request.post("/api/v1/items", { data: { place_id: placeId, name } });
  expect(response.status(), await response.text()).toBe(201);
  return ((await response.json()) as { id: string }).id;
}

async function secondWindow(
  browser: Browser,
  baseURL: string | undefined,
  member: Member,
  path: string,
  title: string,
) {
  const context = await newBrowserContext(browser, { viewport: computer, baseURL });
  const page = await context.newPage();
  const live = observeLive(page);
  await signInAs(page, member);
  await open(page, path, title);
  await live.connected();
  return { context, page };
}

for (const viewport of [phone, computer]) {
  const touch = viewport === phone;
  signedIn.describe(`pictures at ${viewport.width}px`, () => {
    signedIn.use({ viewport, hasTouch: touch });

    signedIn(
      "gives a place a picture, replaces and removes it, and a second window follows",
      async ({ page, context, browser, member, baseURL }) => {
        const [garage] = await createPath(context.request, ["Garage"]);
        await open(page, `/things/${garage}`, "Garage");
        const other = await secondWindow(browser, baseURL, member, `/things/${garage}`, "Garage");
        try {
          if (touch) await expect(page.getByRole("button", { name: "Take a photo", exact: true })).toBeVisible();
          await choose(page, addKey(page, touch), png(await plainPicture(page, red)));
          await expect(page.getByText("Picture saved.")).toBeVisible();
          expect(await topColour(image(page, "Garage"))).toBe("red");
          await expect(image(other.page, "Garage")).toBeVisible();
          expect(await topColour(image(other.page, "Garage"))).toBe("red");

          const first = await image(page, "Garage").getAttribute("src");
          await choose(page, replaceKey(page, touch), png(await plainPicture(page, green)));
          await expect(image(page, "Garage")).not.toHaveAttribute("src", first!);
          expect(await topColour(image(page, "Garage"))).toBe("green");
          await expect(image(other.page, "Garage")).not.toHaveAttribute("src", first!);
          expect(await topColour(image(other.page, "Garage"))).toBe("green");
          // The replaced picture is erased: its address answers nothing.
          await expect.poll(async () => (await context.request.get(first!)).status()).toBe(404);

          const second = await image(page, "Garage").getAttribute("src");
          await remove(page, "Garage");
          await expect(image(other.page, "Garage")).toHaveCount(0);
          await expect.poll(async () => (await context.request.get(second!)).status()).toBe(404);
          await page.reload();
          await expect(addKey(page, touch)).toBeVisible();
          await expect(image(page, "Garage")).toHaveCount(0);
        } finally {
          await other.context.close();
        }
      },
    );

    signedIn(
      "gives an item a picture that its row shows, replaces and removes it",
      async ({ page, context, browser, member, baseURL }) => {
        const [garage] = await createPath(context.request, ["Garage"]);
        const item = await createItem(context.request, garage!, "Drill");
        await open(page, `/things/items/${item}`, "Edit item");
        const other = await secondWindow(browser, baseURL, member, `/things/${garage}`, "Garage");
        const thumb = row(other.page, "Drill").locator("img");
        try {
          await choose(page, addKey(page, touch), png(await plainPicture(page, red)));
          await expect(page.getByText("Picture saved.")).toBeVisible();
          expect(await topColour(image(page, "Drill"))).toBe("red");
          await expect(thumb).toBeVisible();
          expect(await topColour(thumb)).toBe("red");

          const first = await thumb.getAttribute("src");
          await choose(page, replaceKey(page, touch), png(await plainPicture(page, blue)));
          await expect(thumb).not.toHaveAttribute("src", first!);
          expect(await topColour(thumb)).toBe("blue");

          await open(page, `/things/${garage}`, "Garage");
          expect(await topColour(row(page, "Drill").locator("img"))).toBe("blue");
          await row(page, "Drill").getByRole("link", { name: "Drill" }).click();
          await remove(page, "Drill");
          await expect(thumb).toHaveCount(0);
          await open(page, `/things/${garage}`, "Garage");
          await expect(row(page, "Drill")).toBeVisible();
          await expect(row(page, "Drill").locator("img")).toHaveCount(0);
        } finally {
          await other.context.close();
        }
      },
    );

    signedIn("holds the picture of a new item until it is saved", async ({ page, context }) => {
      const [garage] = await createPath(context.request, ["Garage"]);
      await open(page, `/things/items/new?place=${garage}`, "New item");
      const writes: string[] = [];
      page.on("request", (request) => {
        if (request.method() !== "GET" && request.url().includes("/api/v1/items")) writes.push(request.method());
      });
      await page.getByLabel("Name").fill("Ladder");
      await choose(page, addKey(page, touch), png(await plainPicture(page, green)));
      await expect(image(page, "Ladder")).toBeVisible();
      expect(writes).toEqual([]);
      await page.getByRole("button", { name: "Save", exact: true }).click();
      await expect(page).not.toHaveURL(/\/items\/new/);
      await page.goto(`/things/${garage}`);
      expect(await topColour(row(page, "Ladder").locator("img"))).toBe("green");
    });

    signedIn("gives Home a picture that a second window shows", async ({ page, context, browser, member, baseURL }) => {
      const [home] = await listPlaces(context.request);
      await open(page, "/things", "Things");
      const other = await secondWindow(browser, baseURL, member, "/things", "Things");
      try {
        await choose(page, addKey(page, touch), png(await plainPicture(page, blue)));
        expect(await topColour(image(page, home!.name))).toBe("blue");
        expect(await topColour(image(other.page, home!.name))).toBe("blue");
        await remove(page, home!.name);
        await expect(image(other.page, home!.name)).toHaveCount(0);
      } finally {
        await other.context.close();
      }
    });

    signedIn("says plainly why a file is refused and keeps what was there", async ({ page, context }) => {
      const [garage] = await createPath(context.request, ["Garage"]);
      await open(page, `/things/${garage}`, "Garage");
      await choose(page, addKey(page, touch), png(await plainPicture(page, red)));
      await expect(page.getByText("Picture saved.")).toBeVisible();
      const kept = (await image(page, "Garage").getAttribute("src"))!;
      const stillThere = async () => {
        await expect(image(page, "Garage")).toHaveAttribute("src", kept);
        expect((await context.request.get(kept)).status()).toBe(200);
      };
      let sent = 0;
      page.on("request", (request) => {
        if (request.method() === "PUT" && request.url().endsWith("/picture")) sent++;
      });
      const offer = (file: File) => choose(page, replaceKey(page, touch), file);

      await offer({ name: "list.txt", mimeType: "text/plain", buffer: Buffer.from("no") });
      await expect(page.getByText(words("en", "picture.wrongType"))).toBeVisible();
      await stillThere();
      await offer(png(Buffer.alloc(10_000_001)));
      await expect(page.getByText(words("en", "picture.tooLarge"))).toBeVisible();
      await stillThere();
      expect(sent).toBe(0);

      // The name and type say picture and the content does not: only the server can tell.
      await offer({ name: "drawing.jpg", mimeType: "image/jpeg", buffer: Buffer.from("this is not a picture") });
      await expect(page.getByText("That file can't be used.")).toBeVisible();
      await stillThere();
      const cut = (await phonePhoto(page)).subarray(0, 700);
      await offer({ name: "cut.jpg", mimeType: "image/jpeg", buffer: cut });
      await expect(page.getByText("That picture can't be read.")).toBeVisible();
      await stillThere();
      expect(sent).toBe(2);

      await offer(png(await plainPicture(page, green)));
      await expect(image(page, "Garage")).not.toHaveAttribute("src", kept);
      await expect(page.getByText("That picture can't be read.")).toHaveCount(0);
    });
  });
}

signedIn(
  "serves a phone's photo upright, without its notes, to members only",
  async ({ page, context, browser, baseURL }) => {
    const [garage] = await createPath(context.request, ["Garage"]);
    await open(page, `/things/${garage}`, "Garage");
    const photo = await phonePhoto(page);
    const traces = ["Exif", "GPS", "II*\0", "http://ns.adobe.com"];
    for (const trace of traces) expect(photo.includes(trace)).toBe(true);
    await choose(page, addKey(page, false), { name: "photo.jpg", mimeType: "image/jpeg", buffer: photo });

    const picture = image(page, "Garage");
    expect(await topColour(picture)).toBe("red");
    const size = await picture.evaluate((one: HTMLImageElement) => [one.naturalWidth, one.naturalHeight]);
    expect(size).toEqual([400, 600]);

    const address = (await picture.getAttribute("src"))!;
    for (const copy of [address, address.replace("size=large", "size=small")]) {
      const response = await context.request.get(copy);
      expect(response.status()).toBe(200);
      const body = await response.body();
      for (const trace of traces) expect(body.includes(trace)).toBe(false);
    }

    const stranger = await newBrowserContext(browser, { baseURL });
    try {
      expect((await stranger.request.get(address)).status()).toBe(401);
    } finally {
      await stranger.close();
    }
  },
);
