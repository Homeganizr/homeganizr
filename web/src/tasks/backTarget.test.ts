import { backTarget, fromUpcoming } from "./backTarget";

test("Upcoming is recognised by the rules its route matches with: a trailing slash, any case, a search or a hash", () => {
  for (const from of ["/upcoming", "/upcoming/", "/Upcoming", "/UPCOMING/", "/upcoming?day=2026-12-12", "/upcoming/?x=1", "/upcoming#top"]) {
    expect(fromUpcoming(from)).toBe(true);
  }
});

test("nothing else is Upcoming", () => {
  for (const from of ["/now", "/", "/upcomingx", "/upcoming/more", "/tasks/upcoming", "/now?upcoming"]) {
    expect(fromUpcoming(from)).toBe(false);
  }
});

test("the editor goes back to where it came from, search included, and to Now otherwise", () => {
  expect(backTarget({ from: "/upcoming/?day=2026-12-12" })).toBe("/upcoming/?day=2026-12-12");
  expect(backTarget({ from: "/tasks/x" })).toBe("/now");
  expect(backTarget({ from: "//elsewhere.example" })).toBe("/now");
  expect(backTarget(null)).toBe("/now");
});
