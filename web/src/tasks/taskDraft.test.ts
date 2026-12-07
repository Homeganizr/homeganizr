import { id, task } from "../test/tasks";
import { backTarget, savedFor } from "./backTarget";
import { draftOf, inputOf, isDay, newDraft, scheduleOf } from "./taskDraft";

const today = "2026-12-02";

test("a new task: nothing typed, on a day, today, nobody, no room", () => {
  expect(newDraft(today)).toEqual({ title: "", notes: "", mode: "scheduledDay", date: today, assigneeId: "", roomId: "" });
});

test("a task becomes a draft and back, whatever its date", () => {
  const dated = task(1, "A", { notes: "n", schedule: { kind: "oneOff", when: { mode: "deadline", date: "2026-12-20" } }, assignee_id: id("a", 1), room_id: id("b", 1) });
  expect(draftOf(dated, today)).toEqual({ title: "A", notes: "n", mode: "deadline", date: "2026-12-20", assigneeId: id("a", 1), roomId: id("b", 1) });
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
