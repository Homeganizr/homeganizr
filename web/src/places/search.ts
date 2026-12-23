/** Without case and accents. */
const fold = (text: string) => text.normalize("NFD").replace(/\p{M}/gu, "").toLowerCase();

/** One letter wrong, missing, extra, or two swapped. */
function near(a: string, b: string): boolean {
  if (Math.abs(a.length - b.length) > 1) return false;
  let i = 0;
  while (i < a.length && a[i] === b[i]) i += 1;
  return (
    a.slice(i + 1) === b.slice(i + 1) ||
    a.slice(i + 1) === b.slice(i) ||
    a.slice(i) === b.slice(i + 1) ||
    (a[i] === b[i + 1] && a[i + 1] === b[i] && a.slice(i + 2) === b.slice(i + 2))
  );
}

/** Whether a name answers a search: ignoring case and accents, and forgiving one typing mistake. */
export function matches(name: string, query: string): boolean {
  const n = fold(name);
  const q = fold(query);
  if (n.includes(q)) return true;
  return q.length > 3 && n.split(/\s+/).some((word) => near(word.slice(0, q.length), q) || near(word, q));
}
