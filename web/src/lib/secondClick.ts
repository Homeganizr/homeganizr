/**
 * The second click of a double click (and the third of a triple). A row changes under the pointer when it is pressed
 * (Discard gives way to Undo, Undo to Discard), so such a click is never taken for a press of what has just appeared.
 * A single click (detail 1) and a key press (detail 0) always count.
 */
export const secondClick = (event: Event) => event instanceof MouseEvent && event.detail > 1;
