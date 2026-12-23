import { fireEvent, render, screen } from "@testing-library/react";
import { keepClearOfKeys } from "./pinnedKeys";

afterEach(() => document.documentElement.removeAttribute("style"));

test("a tap brings a control or its label clear of the keys, and a tap on anything else moves nothing", () => {
  document.documentElement.style.setProperty("--pinned-keys-height", "90px");
  render(
    <div {...keepClearOfKeys}>
      <p>A hint</p>
      <label htmlFor="name">Name</label>
      <input id="name" />
      <button type="button">
        <span>Move</span>
      </button>
    </div>,
  );
  const moved: Element[] = [];
  for (const element of document.querySelectorAll<HTMLElement>("p, label, input, button, span, div"))
    element.scrollIntoView = () => void moved.push(element);
  fireEvent.click(screen.getByText("A hint"));
  fireEvent.click(screen.getByText("A hint").parentElement!);
  expect(moved).toEqual([]);
  fireEvent.click(screen.getByText("Move"));
  expect(moved).toEqual([screen.getByRole("button")]);
});
