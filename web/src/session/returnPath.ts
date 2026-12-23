/**
 * Where to go after signing in: the path asked for, only when it is an address of this same origin. The browser's own
 * reading of an address decides ("\\" counts as "/" and tabs are dropped), not the look of the string.
 */
export function returnPath(from: unknown): string {
  if (typeof from !== "string" || !from.startsWith("/")) return "/now";
  let url: URL;
  try {
    url = new URL(from, window.location.origin);
  } catch {
    return "/now";
  }
  // A path that itself starts with "//" would be read as another host by what follows it.
  if (url.origin !== window.location.origin || url.pathname.startsWith("//")) return "/now";
  return `${url.pathname}${url.search}${url.hash}`;
}
