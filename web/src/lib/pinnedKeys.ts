import type { FocusEvent, MouseEvent } from "react";

/**
 * On a phone a form's Save and Cancel keys are pinned to the foot of the screen, over the page. The keys say how tall
 * they are here (they wrap, so it depends on the width and the language), the page keeps that room free when it scrolls
 * (see base.css), and a control that is reached is scrolled clear of them.
 */
const height = "--pinned-keys-height";
/** Room for the focus ring between the control and the keys. */
const ring = 8;

/** The ref of the element holding the keys. It counts only while they are pinned: on a computer they are in the page. */
export function pinnedKeys(keys: HTMLElement | null) {
  if (!keys) return;
  const root = document.documentElement;
  const measure = () => {
    if (getComputedStyle(keys).position === "fixed") root.style.setProperty(height, `${keys.offsetHeight + ring}px`);
    else root.style.removeProperty(height);
  };
  measure();
  const observer = typeof ResizeObserver === "undefined" ? null : new ResizeObserver(measure);
  observer?.observe(keys);
  return () => {
    observer?.disconnect();
    root.style.removeProperty(height);
  };
}

/** Scrolls a control, or a line about one, clear of the keys. Nothing moves where no keys are pinned. */
export function reveal(control: EventTarget) {
  if (!(control instanceof HTMLElement) || !document.documentElement.style.getPropertyValue(height)) return;
  // A radio or a checkbox may be drawn by its label.
  const toggle = control instanceof HTMLInputElement && (control.type === "radio" || control.type === "checkbox");
  const drawn = toggle ? (control.labels?.[0] ?? control) : control;
  drawn.scrollIntoView?.({ block: "nearest" });
}

/**
 * The handlers of the form the keys belong to. The keyboard's focus is followed at once; a pointer only once its press
 * is over, so that nothing moves from under it.
 */
export const keepClearOfKeys = {
  onFocus(event: FocusEvent<HTMLElement>) {
    // Not what is in a dialog opened from the form: it is not under the keys.
    if (event.currentTarget.contains(event.target) && event.target.matches(":focus-visible")) reveal(event.target);
  },
  onClick(event: MouseEvent<HTMLElement>) {
    // Only a press on a control: a tap on a hint or on blank space moves nothing.
    const control = (event.target as Element).closest("input, textarea, select, button, a, label");
    if (control && event.currentTarget.contains(control)) reveal(control);
  },
};
