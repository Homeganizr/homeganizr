import { browserTimeZone, timeZoneChoices, zoneCity } from "./timeZones";

test.each([
  ["Europe/Paris", "Paris"],
  ["America/Argentina/Buenos_Aires", "Buenos Aires"],
  ["America/Port-au-Prince", "Port-au-Prince"],
  ["Asia/Ho_Chi_Minh", "Ho Chi Minh"],
  ["UTC", "UTC"],
  ["", ""],
])("the line shows %s as %s", (zone, city) => {
  expect(zoneCity(zone)).toBe(city);
});

test("the picker keeps the full names, and always offers the current zone and UTC", () => {
  const zones = timeZoneChoices("Mars/Olympus_Mons");
  expect(zones).toContain("Mars/Olympus_Mons");
  expect(zones).toContain("UTC");
});

test("the browser's zone is a name, UTC where it does not say", () => {
  expect(browserTimeZone().length).toBeGreaterThan(0);
});
