import { MutationObserver, QueryClient, type MutationObserverOptions } from "@tanstack/react-query";
import { vi } from "vitest";
import { openLiveConnection } from "../live/connection";
import { FakeWebSocket } from "../test/fakeWebSocket";
import { sam, type Me } from "../test/server";
import { readPendingLanguage } from "./pendingLanguage";
import { meQuery, saveLanguageMutation, sessionKeys, signInMutation, signOutMutation } from "./queries";

/**
 * Every order of the events that can reach the session while a language save is on its way, checked against the
 * invariants rather than against a scenario. The member Sam (English) chooses Spanish; a reconnect's read of `me` is
 * on its way; in some families Sam has also pressed Sign out. Then each event of the family happens, in every order:
 *
 * - L: the live `me.updated` with what the server holds (only when it holds Spanish: a refused save publishes nothing;
 *   and in half the cases it is missed, the socket being away)
 * - G: the read answers, with a snapshot from before the save was written (English) or after (what the server holds)
 * - S: the save answers OK, is refused, or its answer is lost (the server wrote it, the answer never came)
 * - E: the live `session.ended`
 * - D: the answer to this window's sign-out arrives (late)
 * - I: someone signs in, Sam again or Alex (only after E or D: the sign-in screen is shown only then)
 * - C: the member now signed in chooses French, a save that is never answered (only after I and D)
 *
 * In half the cases a first read (the one a dropped socket makes) has already answered, from before the save was
 * written, when the reconnect's read starts. The server's session cookie is modelled too: the sign-out's answer clears it, the sign-in's answer sets a new one.
 */

type Save = "ok" | "refused" | "lost";
type Read = "before" | "after";
type Who = "sam" | "alex";
type Event = "L" | "G" | "S" | "E" | "D" | "I" | "C";
type Case = { events: Event[]; save: Save; read: Read; who: Who | null; earlier: boolean };

const alex: Me = { ...sam, member: { ...sam.member, id: "alex-id", name: "Alex" } };
const withLanguage = (me: Me, language: Me["member"]["language"]): Me => ({ ...me, member: { ...me.member, language } });

function permutations<T>(items: T[]): T[][] {
  if (items.length <= 1) return [items];
  return items.flatMap((item, i) => permutations([...items.slice(0, i), ...items.slice(i + 1)]).map((rest) => [item, ...rest]));
}

const json = (status: number, body: unknown) => new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
const settle = async () => {
  // setImmediate, not setTimeout: a chain of timeouts is slowed to 4ms each, and there are thousands of cases.
  for (let i = 0; i < 3; i++) await new Promise((resolve) => setImmediate(resolve));
};

function cases(): Case[] {
  const all: Case[] = [];
  const families: { events: Event[]; who: (Who | null)[] }[] = [
    { events: ["S", "G", "L"], who: [null] }, // one session, no sign-out
    { events: ["S", "G", "L", "E", "D"], who: [null] }, // signed out, and nobody signs in
    { events: ["S", "G", "L", "E", "D", "I", "C"], who: ["sam", "alex"] }, // signed out, then someone signs in and chooses
  ];
  for (const family of families) {
    for (const save of ["ok", "refused", "lost"] as const) {
      for (const echo of save === "refused" ? [false] : [true, false]) {
        const events = echo ? family.events : family.events.filter((event) => event !== "L");
        for (const order of permutations(events)) {
          const at = (event: Event) => order.indexOf(event);
          if (at("I") >= 0 && at("I") < Math.min(at("E"), at("D"))) continue;
          if (at("C") >= 0 && (at("C") < at("I") || at("C") < at("D"))) continue;
          for (const read of ["before", "after"] as const)
            for (const who of family.who) for (const earlier of [false, true]) all.push({ events: order, save, read, who, earlier });
        }
      }
    }
  }
  return all;
}

/** Runs one case and returns what the invariants are checked against. */
async function run({ events, save, read, who, earlier }: Case) {
  const serverHolds: Me["member"]["language"] = save === "refused" ? "en" : "es";
  const signsOut = events.includes("D");
  const answers: Partial<Record<"G" | "S" | "D", () => void>> = {};
  const server = { cookie: "old" as "old" | "new" | null };
  let saves = 0;
  const signIns = { sam: withLanguage(sam, serverHolds), alex };

  const fetch = vi.spyOn(globalThis, "fetch").mockImplementation(async (input) => {
    const request = input as Request;
    const key = `${request.method} ${new URL(request.url).pathname}`;
    const answer = new Promise<Response>((resolve, reject) => {
      if (key === "GET /api/v1/me") {
        // The page loading, then the earlier read if any (from before the save), then the reconnect's, held; any later one at once.
        const reads = fetch.mock.calls.filter(([r]) => (r as Request).method === "GET").length - (earlier ? 1 : 0);
        if (reads <= 1) return resolve(json(200, sam));
        if (reads === 2) return void (answers.G = () => resolve(json(200, withLanguage(sam, read === "before" ? "en" : serverHolds))));
        return resolve(json(200, withLanguage(sam, serverHolds)));
      }
      if (key === "PATCH /api/v1/me") {
        if (++saves > 1) return; // the new member's choice: never answered
        return void (answers.S = () =>
          save === "ok" ? resolve(json(200, withLanguage(sam, "es"))) : save === "refused" ? resolve(json(500, { code: "unavailable", message: "Boom." })) : reject(new TypeError("Failed to fetch")));
      }
      if (key === "DELETE /api/v1/session") return void (answers.D = () => ((server.cookie = null), resolve(new Response(null, { status: 204 }))));
      if (key === "POST /api/v1/session") return (server.cookie = "new"), resolve(json(200, signIns[who!]));
      reject(new Error(`unexpected ${key}`));
    });
    return new Promise<Response>((resolve, reject) => {
      const abort = () => reject(new DOMException("The operation was aborted.", "AbortError"));
      if (request.signal.aborted) return abort();
      request.signal.addEventListener("abort", abort, { once: true });
      answer.then(resolve, reject);
    });
  });

  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  await client.fetchQuery(meQuery());
  const connection = openLiveConnection(client, "ws://test/live");
  const socket = FakeWebSocket.all[FakeWebSocket.all.length - 1]!;
  socket.open();
  socket.receive({ type: "hello", version: "dev" });
  // Each press as the screens make it; a failure is the screens' to show, so it is only caught here.
  const press = <D, V, C>(options: MutationObserverOptions<D, Error, V, C>, variables: V) =>
    void new MutationObserver(client, options).mutate(variables).catch(() => undefined);

  press(saveLanguageMutation(client), "es");
  if (earlier) await client.refetchQueries({ queryKey: sessionKeys.me });
  void client.refetchQueries({ queryKey: sessionKeys.me });
  if (signsOut) press(signOutMutation(client), undefined);
  await settle();

  // The session's last event: a sign-in is sent only once the sign-out is answered, so it comes after every end of
  // this window's own session; a session.ended after it comes from the old session's socket and ends nothing.
  const lastSessionEvent = who ? "start" : events.includes("E") || events.includes("D") ? "end" : "start";
  for (const event of events) {
    if (event === "L") socket.receive({ type: "me.updated", me: withLanguage(sam, "es") });
    if (event === "E") socket.receive({ type: "session.ended" });
    if (event === "G" || event === "S" || event === "D") answers[event]?.();
    if (event === "I") press(signInMutation(client), { email: "x@example.com", password: "correct horse" });
    if (event === "C") press(saveLanguageMutation(client), "fr");
    await settle();
  }
  await settle();
  const busy = client.isMutating() - (events.includes("C") ? 1 : 0);
  connection.close();
  fetch.mockRestore();
  return { me: client.getQueryData<Me | null>(sessionKeys.me), pending: readPendingLanguage(), busy, serverHolds, lastSessionEvent, signIns, cookie: server.cookie };
}

afterEach(() => window.localStorage.clear());

test("every order of the events around a language save, a sign-out and a sign-in keeps the session's invariants", async () => {
  const all = cases();
  const broken: string[] = [];
  for (const c of all) {
    const { me, pending, busy, serverHolds, lastSessionEvent, signIns, cookie } = await run(c);
    const name = `${c.events.join(" ")} | save ${c.save}, read ${c.read}${c.earlier ? ", after an earlier read" : ""}${c.who ? `, sign-in as ${c.who}` : ""}`;
    const fail = (why: string) => broken.push(`${name}: ${why} (me ${me === null ? "null" : `${me?.member.id}/${me?.member.language}`}, pending ${JSON.stringify(pending)})`);
    if (busy) fail("a request was still pending");
    // The entry is null exactly when the last session event was an end; after a sign-in it is who signed in.
    if (lastSessionEvent === "end") {
      if (me !== null) fail("signed out, but the entry is not null");
      if (pending) fail("a pending choice survived the end of the session");
      continue;
    }
    if (!me) {
      fail("the entry is null although the session goes on");
      continue;
    }
    const expected = c.who ? withLanguage(signIns[c.who], "fr") : withLanguage(sam, serverHolds);
    if (me.member.id !== expected.member.id) fail("another member's data");
    if (c.who && cookie !== "new") fail("the new session's cookie was cleared by the old sign-out's answer");
    if (c.who && (pending?.member !== me.member.id || pending.language !== "fr")) fail("the new member's own choice is not pending");
    // One member's pending choice never appears under another, and none survives into a new session.
    if (pending && pending.member !== me.member.id) fail("a pending choice under another member");
    // Shown: the pending choice while there is one, otherwise what the server holds.
    if (pending ? me.member.language !== pending.language : me.member.language !== expected.member.language) fail("the wrong language");
    // No pending choice survives a confirmation (the save's answer, or a snapshot that says the same language).
    const confirmed = !c.who && (c.save === "ok" || c.events.includes("L") || (c.read === "after" && serverHolds === "es"));
    if (pending && confirmed) fail("a pending choice survived its confirmation");
  }
  expect(broken).toEqual([]);
  expect(all.length).toBe(21_720); // so that a change to the families is seen
}, 120_000);
