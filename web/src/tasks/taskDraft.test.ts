import { id, task } from "../test/tasks";
import { backTarget, savedFor } from "./backTarget";
import { draftOf, inputOf, isDay, isEvery, laterDayOf, newDraft, problemOf, refusedFieldOf, scheduleOf } from "./taskDraft";

const today = "2026-12-02";

test("a new task: nothing typed, on a day, today, nobody, no room", () => {
  expect(newDraft(today)).toMatchObject({ title: "", notes: "", kind: "oneOff", mode: "scheduledDay", date: today, assigneeId: "", roomId: "" });
});

test("made to repeat, a new task starts at every 1 month, first due today, with no end", () => {
  expect(newDraft(today)).toMatchObject({ every: "1", unit: "months", firstDue: today, hasEnd: false, endDate: "" });
});

test("a task becomes a draft and back, whatever its date", () => {
  const dated = task(1, "A", { notes: "n", schedule: { kind: "oneOff", when: { mode: "deadline", date: "2026-12-20" } }, assignee_id: id("a", 1), room_id: id("b", 1) });
  expect(draftOf(dated, today)).toMatchObject({ title: "A", notes: "n", kind: "oneOff", mode: "deadline", date: "2026-12-20", assigneeId: id("a", 1), roomId: id("b", 1) });
  expect(inputOf(draftOf(dated, today))).toEqual({
    title: "A",
    notes: "n",
    schedule: { kind: "oneOff", when: { mode: "deadline", date: "2026-12-20" } },
    assignee_id: id("a", 1),
    room_id: id("b", 1),
  });
  expect(draftOf(task(2, "B"), today)).toMatchObject({ mode: "noDate", date: today, notes: "", assigneeId: "", roomId: "" });
});

test("the body leaves out what is empty, and never cuts or cleans what was typed", () => {
  const draft = { ...newDraft(today), title: "  spaced title  ", notes: "   ", mode: "noDate" as const };
  expect(inputOf(draft)).toEqual({ title: "  spaced title  ", schedule: { kind: "oneOff", when: { mode: "noDate" } } });
  expect(inputOf({ ...draft, notes: " a\n\nb " })?.notes).toBe(" a\n\nb ");
});

test("a day mode without a valid day has no schedule", () => {
  expect(scheduleOf({ ...newDraft(today), date: "" })).toBeNull();
  expect(inputOf({ ...newDraft(today), title: "x", date: "2026-1-2" })).toBeNull();
  expect(isDay("2026-12-02")).toBe(true);
});

test("the editor comes back to a path of this app, and to Now otherwise", () => {
  expect(backTarget({ from: "/house" })).toBe("/house");
  expect(backTarget({ from: "/now?x=1" })).toBe("/now?x=1");
  for (const bad of [undefined, null, {}, { from: 3 }, { from: "https://evil.example" }, { from: "//evil.example" }, { from: "/tasks/abc" }]) {
    expect(backTarget(bad)).toBe("/now");
  }
});

test("what the editor leaves for Now is a day, or nothing", () => {
  expect(savedFor({ saved: { date: "2026-12-12" } })).toBe("2026-12-12");
  expect(savedFor(null)).toBeNull();
  expect(savedFor({ saved: {} })).toBeNull();
});

describe("a task that repeats after completion", () => {
  const repeating = task(3, "Change AC filter", {
    notes: "n",
    schedule: { kind: "afterCompletion", every: 2, unit: "weeks", firstDue: "2026-11-20", end: "2027-06-30" },
    assignee_id: id("a", 1),
  });

  test("opens as itself and saves back unchanged when untouched, even with a first due date in the past", () => {
    const draft = draftOf(repeating, today);
    expect(draft).toMatchObject({ kind: "afterCompletion", every: "2", unit: "weeks", firstDue: "2026-11-20", hasEnd: true, endDate: "2027-06-30" });
    expect(inputOf(draft)).toEqual({
      title: "Change AC filter",
      notes: "n",
      schedule: { kind: "afterCompletion", every: 2, unit: "weeks", firstDue: "2026-11-20", end: "2027-06-30" },
      assignee_id: id("a", 1),
    });
  });

  test("a task without an end opens with the switch off and sends no end", () => {
    const open = task(4, "B", { schedule: { kind: "afterCompletion", every: 1, unit: "months", firstDue: today } });
    const draft = draftOf(open, today);
    expect(draft).toMatchObject({ hasEnd: false, endDate: "" });
    expect(inputOf(draft)?.schedule).toEqual({ kind: "afterCompletion", every: 1, unit: "months", firstDue: today });
  });

  test("the other kind's fields start as for a new task, and are kept when the kind changes and changes back", () => {
    const draft = draftOf(repeating, today);
    expect(draft).toMatchObject({ mode: "scheduledDay", date: today });
    const asOneOff = { ...draft, kind: "oneOff" as const };
    expect(inputOf(asOneOff)?.schedule).toEqual({ kind: "oneOff", when: { mode: "scheduledDay", date: today } });
    expect(inputOf({ ...asOneOff, kind: "afterCompletion" })?.schedule).toMatchObject({ every: 2, unit: "weeks" });
  });

  test("the end date is left out while the switch is off, and kept for when it is on again", () => {
    const draft = { ...draftOf(repeating, today), hasEnd: false };
    expect(draft.endDate).toBe("2027-06-30");
    expect(scheduleOf(draft)).toEqual({ kind: "afterCompletion", every: 2, unit: "weeks", firstDue: "2026-11-20" });
  });

  test("an interval is a whole number from 1 to 999", () => {
    for (const bad of ["", "0", "1000", "-1", "1.5", "abc", " 2"]) expect(isEvery(bad), bad).toBe(false);
    for (const good of ["1", "12", "999"]) expect(isEvery(good), good).toBe(true);
  });

  test("what is missing is told, in the order the form reads", () => {
    const base = { ...newDraft(today), kind: "afterCompletion" as const };
    expect(problemOf(base)).toBeNull();
    expect(problemOf({ ...base, every: "" })).toBe("every");
    expect(problemOf({ ...base, every: "", firstDue: "" })).toBe("every");
    expect(problemOf({ ...base, firstDue: "" })).toBe("firstDue");
    expect(problemOf({ ...base, hasEnd: true })).toBe("end");
    expect(problemOf({ ...base, hasEnd: true, endDate: "2027-01-01" })).toBeNull();
    expect(scheduleOf({ ...base, hasEnd: true })).toBeNull();
    expect(inputOf({ ...base, title: "x", every: "0" })).toBeNull();
    // a one-off's own fields do not count while it repeats, and the other way round
    expect(problemOf({ ...base, date: "" })).toBeNull();
    expect(problemOf({ ...newDraft(today), firstDue: "", every: "" })).toBeNull();
  });

  test("a refusal of the server is put at the end date when that is the date at fault, else at the first due date", () => {
    const base = { ...newDraft(today), kind: "afterCompletion" as const, hasEnd: true };
    expect(refusedFieldOf({ ...base, endDate: "2026-12-01" }, today)).toBe("end"); // before today
    expect(refusedFieldOf({ ...base, firstDue: "2026-12-10", endDate: "2026-12-05" }, today)).toBe("end"); // before the first due date
    expect(refusedFieldOf({ ...base, firstDue: "2026-12-01", endDate: "2027-01-01" }, today)).toBe("firstDue"); // in the past
    expect(refusedFieldOf({ ...base, hasEnd: false, firstDue: "2026-12-01" }, today)).toBe("firstDue");
    expect(refusedFieldOf(newDraft(today), today)).toBe("date");
  });

  test("a first due date later than today is a later day; today or earlier is not", () => {
    const schedule = (firstDue: string) => ({ kind: "afterCompletion" as const, every: 1, unit: "months" as const, firstDue });
    expect(laterDayOf(schedule("2026-12-12"), today)).toBe("2026-12-12");
    expect(laterDayOf(schedule(today), today)).toBeNull();
    expect(laterDayOf(schedule("2026-11-01"), today)).toBeNull();
    expect(laterDayOf({ kind: "oneOff", when: { mode: "scheduledDay", date: "2026-12-12" } }, today)).toBe("2026-12-12");
    expect(laterDayOf({ kind: "oneOff", when: { mode: "deadline", date: "2026-12-12" } }, today)).toBeNull();
    expect(laterDayOf({ kind: "oneOff", when: { mode: "noDate" } }, today)).toBeNull();
  });
});
