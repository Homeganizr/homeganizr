import { render, screen, waitFor } from "@testing-library/react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { act } from "react";
import { i18n, refetchOnLanguageChange, setLanguage } from "../../i18n";
import { SchedulePlain, type Schedule } from "./SchedulePlain";

const schedule: Schedule = { kind: "calendar", from: "2026-12-05", rule: { pattern: "weekdays", every: 1, weekdays: ["monday", "thursday"] } };

const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

let stop: () => void;
let fetchSpy: ReturnType<typeof vi.spyOn>;
beforeEach(() => {
  fetchSpy = vi.spyOn(globalThis, "fetch");
});
afterEach(() => {
  stop?.();
  fetchSpy.mockRestore();
});

function show() {
  const client = new QueryClient();
  stop = refetchOnLanguageChange(client);
  render(
    <QueryClientProvider client={client}>
      <SchedulePlain schedule={schedule} />
    </QueryClientProvider>,
  );
}

const sentRequest = (call: number) => fetchSpy.mock.calls[call][0] as Request;

test("shows the sentence, the note and the next dates, formatted", async () => {
  fetchSpy.mockResolvedValue(
    json(200, { sentence: "Monday and Thursday, every week.", note: "Fixed to the calendar.", nextDates: ["2026-12-07", "2026-12-10"] }),
  );
  show();
  expect(screen.getByText("Working out the schedule…")).toBeInTheDocument();
  expect(await screen.findByText("Monday and Thursday, every week.")).toBeInTheDocument();
  expect(screen.getByText("Fixed to the calendar.")).toBeInTheDocument();
  expect(screen.getByText("Monday 7 December 2026")).toBeInTheDocument();
  expect(screen.getByText("Thursday 10 December 2026")).toBeInTheDocument();
  const request = sentRequest(0);
  expect(request.method).toBe("POST");
  expect(new URL(request.url).pathname).toBe("/api/v1/schedule/preview");
  expect(request.headers.get("Accept-Language")).toBe("en");
  expect(await request.clone().json()).toEqual(schedule);
});

test("leaves out the note and the dates when there are none", async () => {
  fetchSpy.mockResolvedValue(json(200, { sentence: "Whenever.", nextDates: [] }));
  show();
  expect(await screen.findByText("Whenever.")).toBeInTheDocument();
  expect(screen.queryByText("Next dates")).not.toBeInTheDocument();
});

test("shows the server's message when it refuses the schedule", async () => {
  fetchSpy.mockResolvedValue(json(422, { code: "invalid_schedule", message: "The end date is before the start date." }));
  show();
  expect(await screen.findByText("The end date is before the start date.")).toBeInTheDocument();
});

test("shows a plain sentence of ours when the server cannot be reached", async () => {
  fetchSpy.mockRejectedValue(new TypeError("Failed to fetch"));
  show();
  expect(await screen.findByText(/could not be read out just now/)).toBeInTheDocument();
  expect(screen.queryByText(/Failed to fetch/)).not.toBeInTheDocument();
});

test("asks again in the new language when the language changes", async () => {
  fetchSpy.mockImplementation(async (input: RequestInfo | URL) => {
    const french = (input as Request).headers.get("Accept-Language") === "fr";
    return json(200, { sentence: french ? "Lundi et jeudi, chaque semaine." : "Monday and Thursday, every week.", nextDates: ["2026-12-07"] });
  });
  show();
  expect(await screen.findByText("Monday and Thursday, every week.")).toBeInTheDocument();
  expect(screen.getByText("Monday 7 December 2026")).toBeInTheDocument();

  await act(async () => {
    await setLanguage("fr");
  });
  await waitFor(() => expect(screen.getByText("Lundi et jeudi, chaque semaine.")).toBeInTheDocument());
  expect(screen.getByText("lundi 7 décembre 2026")).toBeInTheDocument();
  expect(fetchSpy).toHaveBeenCalledTimes(2);
  expect(i18n.language).toBe("fr");
});
