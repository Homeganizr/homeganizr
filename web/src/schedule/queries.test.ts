import { QueryClient } from "@tanstack/react-query";
import { removeMemberQueries } from "../lib/queryKeys";
import { scheduleKeys, schedulePreviewQuery, type Schedule } from "./queries";

const schedule: Schedule = { kind: "calendar", from: "2026-12-05", rule: { pattern: "weekdays", every: 1, weekdays: ["monday"] } };
const preview = { sentence: "Every Monday.", note: null, nextDates: ["2026-12-07"] };
const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

afterEach(() => vi.restoreAllMocks());

test("the key belongs to the member, carries the language and the schedule", () => {
  expect(scheduleKeys.preview("fr", schedule)).toEqual(["member", "fr", "schedule-preview", schedule]);
  expect(schedulePreviewQuery("fr", schedule).queryKey).toEqual(scheduleKeys.preview("fr", schedule));
});

test("it posts the schedule and is dropped at sign-out", async () => {
  const fetchSpy = vi.spyOn(globalThis, "fetch").mockResolvedValue(json(200, preview));
  const client = new QueryClient();
  await expect(client.fetchQuery(schedulePreviewQuery("en", schedule))).resolves.toEqual(preview);
  expect(fetchSpy).toHaveBeenCalledTimes(1);
  removeMemberQueries(client);
  expect(client.getQueryData(scheduleKeys.preview("en", schedule))).toBeUndefined();
});

test("the server's message is kept when it refuses", async () => {
  vi.spyOn(globalThis, "fetch").mockResolvedValue(json(400, { code: "bad", message: "Pick a day." }));
  await expect(new QueryClient().fetchQuery(schedulePreviewQuery("en", schedule))).rejects.toMatchObject({ message: "Pick a day." });
});
