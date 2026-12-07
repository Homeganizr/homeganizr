/**
 * Whether the keyboard is still where an interaction started (its row or its form), or nowhere because the control
 * went away. A request that settles late moves focus only then: never from a field the person has gone on to use.
 */
export function keyboardStillIn(scope: Element | null): boolean {
  const active = document.activeElement;
  return !active || active === document.body || (scope?.contains(active) ?? false);
}
