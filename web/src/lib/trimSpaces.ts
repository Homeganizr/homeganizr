/**
 * Drops the spaces (Unicode space separators, Zs) at both ends of a person's name, as the server does. Not
 * `String.prototype.trim`: that also removes tabs, line breaks and the line and paragraph separators, which the server
 * must see so that it can refuse them.
 */
export function trimSpaces(text: string): string {
  // The look-behind lets the end pattern start once per run of spaces, so a long run is not scanned again and again.
  return text.replace(/^\p{Zs}+|(?<!\p{Zs})\p{Zs}+$/gu, "");
}
