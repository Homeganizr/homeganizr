import { render, screen } from "@testing-library/react";
import { TextInput } from "./TextInput";

test("keeps the caller's aria-describedby and adds the hint", () => {
  render(<TextInput label="Title" hint="Short and clear" aria-describedby="title-error" />);
  const described = screen.getByLabelText("Title").getAttribute("aria-describedby")!.split(" ");
  expect(described).toContain("title-error");
  expect(described).toHaveLength(2);
});

test("keeps the caller's aria-describedby when there is no hint", () => {
  render(<TextInput label="Title" aria-describedby="title-error" />);
  expect(screen.getByLabelText("Title")).toHaveAttribute("aria-describedby", "title-error");
});

test("has no aria-describedby when there is nothing to describe it", () => {
  render(<TextInput label="Title" multiline />);
  expect(screen.getByLabelText("Title")).not.toHaveAttribute("aria-describedby");
});
