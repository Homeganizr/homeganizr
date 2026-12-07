import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { useState } from "react";
import { OptionCards } from "./OptionCards";

const options = [
  { value: "once", title: "One-off", text: "Happens once." },
  { value: "after", title: "Repeats after completion", text: "The clock restarts." },
];

function Cards({ busy }: { busy?: boolean }) {
  const [value, setValue] = useState("once");
  return <OptionCards legend="Kind" name="kind" value={value} onChange={setValue} options={options} busy={busy} />;
}

test("is a labelled group of radios, each named by its title, described by its line, one chosen", () => {
  render(<Cards />);
  expect(screen.getByRole("group", { name: "Kind" })).toBeInTheDocument();
  expect(screen.getByRole("radio", { name: /One-off/ })).toBeChecked();
  expect(screen.getByRole("radio", { name: /Repeats after completion/ })).not.toBeChecked();
  expect(screen.getByText("The clock restarts.")).toBeVisible();
});

test("a click chooses, and the arrow keys move the choice", async () => {
  const user = userEvent.setup();
  render(<Cards />);
  await user.click(screen.getByText("Repeats after completion"));
  expect(screen.getByRole("radio", { name: /Repeats after completion/ })).toBeChecked();
  await user.keyboard("{ArrowLeft}");
  expect(screen.getByRole("radio", { name: /One-off/ })).toBeChecked();
});

test("when busy the choice cannot change and the cards stay focusable", async () => {
  const user = userEvent.setup();
  render(<Cards busy />);
  await user.click(screen.getByText("Repeats after completion"));
  expect(screen.getByRole("radio", { name: /One-off/ })).toBeChecked();
  expect(screen.getByRole("radio", { name: /Repeats after completion/ })).toHaveAttribute("aria-disabled", "true");
});
