/**
 * Where the editor was opened from, and what it leaves for the screen it returns to. Both travel in the router's
 * location state, so a reload or a link opened by hand simply has none.
 */
export type EditorState = { from?: string };
export type ReturnState = { saved?: { date: string } };

const nowPath = "/now";

/** The path the editor came from, or Now when that is unknown (or not a path of this app). */
export function backTarget(state: unknown): string {
  const from = typeof state === "object" && state !== null && "from" in state ? (state as EditorState).from : undefined;
  return typeof from === "string" && from.startsWith("/") && !from.startsWith("//") && !from.startsWith("/tasks/") ? from : nowPath;
}

/** Whether the editor was opened from Upcoming, where a task saved for a later day shows. */
export const fromUpcoming = (from: string) => from === "/upcoming" || from.startsWith("/upcoming?");

/** The day a saved task will show on Now, when it is not on Now yet, said to the screen the editor returns to. */
export function savedFor(state: unknown): string | null {
  const saved = typeof state === "object" && state !== null && "saved" in state ? (state as ReturnState).saved : undefined;
  return typeof saved?.date === "string" ? saved.date : null;
}
