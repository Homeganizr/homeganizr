import { addDays, dayOfMonth, daysBetween, mondayOf, weekdayIndex, weeksAfter } from "./days";

test("days are counted as plain calendar days, across months, years and clock changes", () => {
  expect(addDays("2026-12-30", 3)).toBe("2027-01-02");
  expect(addDays("2026-03-29", 1)).toBe("2026-03-30");
  expect(addDays("2026-10-25", -1)).toBe("2026-10-24");
  expect(daysBetween("2026-12-02", "2027-01-06")).toBe(35);
});

test("weeks run Monday to Sunday", () => {
  expect(weekdayIndex("2026-12-07")).toBe(0); // a Monday
  expect(weekdayIndex("2026-12-13")).toBe(6); // a Sunday
  expect(mondayOf("2026-12-13")).toBe("2026-12-07");
  expect(mondayOf("2026-12-07")).toBe("2026-12-07");
  expect(dayOfMonth("2026-12-07")).toBe(7);
});

test("weeksAfter counts week boundaries, not days", () => {
  expect(weeksAfter("2026-12-13", "2026-12-13")).toBe(0); // a Sunday, itself
  expect(weeksAfter("2026-12-13", "2026-12-14")).toBe(1); // the next day is already next week
  expect(weeksAfter("2026-12-07", "2026-12-13")).toBe(0);
  expect(weeksAfter("2026-12-07", "2027-01-11")).toBe(5);
});
