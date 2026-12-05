import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { useState } from "react";
import { Button } from "../Button/Button";
import { Dialog } from "./Dialog";

function Harness() {
  const [open, setOpen] = useState(false);
  return (
    <div id="app">
      <Button onClick={() => setOpen(true)}>Open</Button>
      <Dialog
        open={open}
        onClose={() => setOpen(false)}
        barLabel="Delete task"
        title="Delete this task?"
        actions={
          <>
            <Button onClick={() => setOpen(false)}>Keep it</Button>
            <Button variant="discard">Delete task</Button>
          </>
        }
      >
        <p>This cannot be undone.</p>
      </Dialog>
    </div>
  );
}

test("is not rendered while closed", () => {
  render(<Harness />);
  expect(screen.queryByRole("dialog")).not.toBeInTheDocument();
});

test("opens as a labelled modal dialog with focus on its first key", async () => {
  const user = userEvent.setup();
  render(<Harness />);
  await user.click(screen.getByRole("button", { name: "Open" }));
  const dialog = screen.getByRole("dialog", { name: "Delete this task?" });
  expect(dialog).toHaveAttribute("aria-modal", "true");
  expect(screen.getByRole("button", { name: "Keep it" })).toHaveFocus();
});

test("Tab and Shift+Tab stay inside the dialog", async () => {
  const user = userEvent.setup();
  render(<Harness />);
  await user.click(screen.getByRole("button", { name: "Open" }));
  const keep = screen.getByRole("button", { name: "Keep it" });
  const del = screen.getByRole("button", { name: "Delete task" });
  await user.tab();
  expect(del).toHaveFocus();
  await user.tab();
  expect(keep).toHaveFocus();
  await user.tab({ shift: true });
  expect(del).toHaveFocus();
});

test("the page behind is inert while open", async () => {
  const user = userEvent.setup();
  render(<Harness />);
  await user.click(screen.getByRole("button", { name: "Open" }));
  expect(document.getElementById("app")?.parentElement).toHaveAttribute("inert");
});

test("Escape closes it and focus returns to the opener", async () => {
  const user = userEvent.setup();
  render(<Harness />);
  const opener = screen.getByRole("button", { name: "Open" });
  await user.click(opener);
  await user.keyboard("{Escape}");
  expect(screen.queryByRole("dialog")).not.toBeInTheDocument();
  expect(opener).toHaveFocus();
  expect(opener.closest("[inert]")).toBeNull();
});

test("Escape still closes it after a click on the backdrop", async () => {
  const user = userEvent.setup();
  render(<Harness />);
  await user.click(screen.getByRole("button", { name: "Open" }));
  const overlay = screen.getByRole("dialog").parentElement as HTMLElement;
  await user.click(overlay);
  expect(document.body).toHaveFocus();
  await user.keyboard("{Escape}");
  expect(screen.queryByRole("dialog")).not.toBeInTheDocument();
});

test("Tab after a click on the backdrop brings focus back into the dialog", async () => {
  const user = userEvent.setup();
  render(<Harness />);
  await user.click(screen.getByRole("button", { name: "Open" }));
  await user.click(screen.getByRole("dialog").parentElement as HTMLElement);
  await user.tab();
  expect(screen.getByRole("button", { name: "Keep it" })).toHaveFocus();
});
