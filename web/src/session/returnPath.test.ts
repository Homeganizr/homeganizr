import { returnPath } from "./returnPath";

test.each([
  ["/things/0198b000-0000-7000-8000-000000000001", "/things/0198b000-0000-7000-8000-000000000001"],
  ["/things/0198b000-0000-7000-8000-000000000001/label", "/things/0198b000-0000-7000-8000-000000000001/label"],
  ["/tasks?who=me#top", "/tasks?who=me#top"],
])("an address of this app is followed: %j", (from, to) => expect(returnPath(from)).toBe(to));

test.each([
  "//evil.example",
  "//[",
  "//",
  "///",
  "//a:99999",
  "//a b",
  "/\\evil.example",
  "\\\\evil.example",
  "/\t/evil.example",
  "/\n//evil.example",
  "/.//evil.example",
  "/a/..//evil.example",
  "https://evil.example/x",
  "javascript:alert(1)",
  "tasks",
  "",
  42,
  undefined,
])("anything else leads to Now: %j", (from) => expect(returnPath(from)).toBe("/now"));
