import { expect, type Locator, type Page } from "@playwright/test";

/**
 * How a test drives the app. The page is a canvas; over it, Flutter lays an invisible element for each control and text, for
 * screen readers. The app gives them names that do not change with the language: "Names for tests" in app/README.md.
 */

/** The control or the part of the screen with this name, such as "button.save". */
export const byId = (page: Page, id: string): Locator => page.locator(`[flt-semantics-identifier="${id}"]`);

/** Opens an address and waits for its screen. */
export async function open(page: Page, address: string) {
  await page.goto(address);
  await expect(byId(page, "heading.page")).toBeVisible();
}

/** Turns the wheel over the content of the page. */
async function wheel(page: Page, by: number) {
  const { width, height } = page.viewportSize()!;
  await page.mouse.move(width * 0.6, height / 2);
  await page.mouse.wheel(0, by);
}

/**
 * Brings a control to where it can be clicked, with the wheel, as a person does, and waits until it stays there: the page
 * can still be on the move, such as to a field that got the focus. Playwright's own way, also when a control moves away
 * from its click, is to scroll the elements over the canvas. Flutter does not follow that, and the click lands on
 * something else.
 */
async function show(control: Locator) {
  await expect(async () => {
    const away = await control.evaluate(
      async (element) => {
        // Flutter starts to move the elements some frames after what makes them move.
        for (let still = 0, before = NaN; still < 6;) {
          await new Promise(requestAnimationFrame);
          const now = element.getBoundingClientRect().top;
          still = now === before ? still + 1 : 0;
          before = now;
        }
        const { left, top, width, height } = element.getBoundingClientRect();
        const [x, y] = [left + width / 2, top + height / 2];
        return element.contains(document.elementFromPoint(x, y)) ? 0 : y - window.innerHeight * 0.45;
      },
      null,
      { timeout: 2_000 },
    );
    if (away !== 0) await wheel(control.page(), away);
    expect(away, "how far the control is from where it can be clicked").toBe(0);
  }).toPass({ intervals: [20], timeout: 15_000 });
}

/** Clicks a control. */
export async function press(page: Page, id: string) {
  await pressOn(byId(page, id));
}

export async function pressOn(control: Locator) {
  await show(control);
  // A person holds the button for some frames: what a press starts must not take the control away before it ends.
  await control.click({ delay: 50 });
}

/**
 * Types a text into a field, in the place of what it holds. A real `<input>` lies over each field, but Flutter listens to it
 * only from the moment that it has made the field the active one, a frame or more after the click. A text typed before is
 * lost. As it does so it writes the input's `autocorrect` attribute: the test takes that away first and waits for it.
 */
export async function fill(page: Page, id: string, text: string) {
  const input = byId(page, `field.${id}`).locator("input, textarea");
  const isActive = await input.evaluate((element) => {
    if (element === document.activeElement) return true;
    element.removeAttribute("autocorrect");
    return false;
  });
  if (!isActive) await pressOn(input);
  await expect(input).toBeFocused();
  await expect(input).toHaveAttribute("autocorrect", /^(on|off)$/);
  await input.fill(text);
  await expect(input).toHaveValue(text);
}

/** Scrolls down until this part is there: a long screen has names only for what is on it or near it. */
export async function scrollTo(page: Page, id: string) {
  await expect(async () => {
    if ((await byId(page, id).count()) === 0) await wheel(page, page.viewportSize()!.height / 2);
    await expect(byId(page, id)).toBeAttached({ timeout: 250 });
  }).toPass();
}

/** Signs in on the sign-in screen, which must be open. */
export async function signIn(page: Page, { email, password }: { email: string; password: string }) {
  await fill(page, "email", email);
  await fill(page, "password", password);
  await press(page, "button.signin");
}

/** The names of the parts that start with `prefix`, from top to bottom, without that prefix. */
export const idsFrom = (page: Page, prefix: string) =>
  page
    .locator(`[flt-semantics-identifier^="${prefix}"]`)
    .evaluateAll(
      (found, length) =>
        found
          .sort((a, b) => a.getBoundingClientRect().top - b.getBoundingClientRect().top)
          .map((element) => element.getAttribute("flt-semantics-identifier")!.slice(length)),
      prefix.length,
    );

/** Everything that the browser keeps of the page: its address, all entries of its history, and its storage. */
const kept = (page: Page) =>
  page.evaluate(() => {
    // TypeScript does not know this part of the browser yet.
    const { navigation } = window as unknown as { navigation: { entries(): { url: string }[] } };
    return JSON.stringify([
      location.href,
      navigation.entries().map(({ url }) => url),
      history.state,
      { ...localStorage },
      { ...sessionStorage },
    ]);
  });

/** A failure does not print the secret. */
export async function expectKeptNowhere(page: Page, secret: string) {
  expect((await kept(page)).includes(secret), "the secret is kept nowhere").toBe(false);
}
