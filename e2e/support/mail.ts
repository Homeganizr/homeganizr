import { randomBytes } from "node:crypto";
import { setTimeout as sleep } from "node:timers/promises";

/** An email that was never used. */
export const uniqueEmail = () => `member-${randomBytes(6).toString("hex")}@example.test`;

type Recipient = { Address: string };
type Summary = { ID: string; To: Recipient[]; Subject: string };
type Detail = { Text: string; HTML: string };

const mailpit = `http://localhost:${process.env.MAILPIT_WEB_PORT ?? 8025}`;

async function read<T>(address: URL): Promise<T> {
  const response = await fetch(address, { signal: AbortSignal.timeout(5_000) });
  if (!response.ok) throw new Error(`Mailpit answered ${response.status}`);
  return (await response.json()) as T;
}

/** Waits for the email to `recipient` with this subject. */
export async function mailArrives(recipient: string, subject: string) {
  const search = new URL("/api/v1/search", mailpit);
  search.searchParams.set("query", `to:${recipient}`);
  const deadline = Date.now() + 15_000;
  do {
    const { messages } = await read<{ messages: Summary[] }>(search);
    if (messages.some(({ To, Subject }) => Subject === subject && To.some(({ Address }) => Address === recipient)))
      return;
    await sleep(200);
  } while (Date.now() < deadline);
  throw new Error(`no email "${subject}" arrived`);
}

/**
 * The link of the email to `recipient` that leads to `path`, such as "/join". Waits for the email. The inbox is shared
 * with the other tests, so each test uses an address of its own.
 *
 * The link holds a secret: no error here shows it.
 */
export async function linkFromMail(recipient: string, path: "/join" | "/reset-password" | "/confirm-email") {
  const search = new URL("/api/v1/search", mailpit);
  search.searchParams.set("query", `to:${recipient}`);
  const seen = new Set<string>();
  const deadline = Date.now() + 15_000;
  do {
    const { messages } = await read<{ messages: Summary[] }>(search);
    for (const { ID, To } of messages) {
      if (seen.has(ID) || !To.some(({ Address }) => Address === recipient)) continue;
      seen.add(ID);
      const mail = await read<Detail>(new URL(`/api/v1/message/${encodeURIComponent(ID)}`, mailpit));
      const href = /<a\s[^>]*href="([^"]+)"/i.exec(mail.HTML)?.[1];
      const link = href && URL.canParse(href) ? new URL(href) : null;
      if (link?.pathname !== path) continue;
      const secret = /^#token=([\w-]+)$/.exec(link.hash)?.[1];
      if (link.search || !secret || !mail.Text.includes(link.href))
        throw new Error(`the email's link to ${path} does not have its secret after the #`);
      return { href: link.href, secret };
    }
    await sleep(200);
  } while (Date.now() < deadline);
  throw new Error(`no email with a link to ${path} arrived`);
}
