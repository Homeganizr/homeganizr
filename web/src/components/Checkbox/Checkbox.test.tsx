import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { useState } from "react";
import { Checkbox } from "./Checkbox";

function Controlled() {
  const [done, setDone] = useState(false);
  return <Checkbox label="Done: Water the plants" checked={done} onChange={(e) => setDone(e.target.checked)} />;
}

test("is a real checkbox named by its label", () => {
  render(<Checkbox label="Done: Water the plants" />);
  expect(screen.getByRole("checkbox", { name: "Done: Water the plants" })).not.toBeChecked();
});

test("toggles with a click and with the space key", async () => {
  const user = userEvent.setup();
  render(<Controlled />);
  const box = screen.getByRole("checkbox");
  await user.click(box);
  expect(box).toBeChecked();
  await user.click(box);
  expect(box).not.toBeChecked();
  box.blur();
  await user.tab();
  expect(box).toHaveFocus();
  await user.keyboard(" ");
  expect(box).toBeChecked();
});

test("a disabled checkbox cannot be changed and is skipped by Tab", async () => {
  const user = userEvent.setup();
  render(<Checkbox label="Done: Locked" disabled />);
  const box = screen.getByRole("checkbox");
  await user.click(box);
  expect(box).not.toBeChecked();
  await user.tab();
  expect(box).not.toHaveFocus();
});
